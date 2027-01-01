import Foundation
import VideoToolbox
import CoreImage
import CryptoKit

// Limit the encoder and the number of frames crossing the network independently.
final class Encoder {
    private var dimensions = CGSize.zero
    private var session: VTCompressionSession?
    private let lock = NSLock()
    private var flight = [Data:Double]()
    private var refresh = true
    private var lastSync = 0.0
    private var rate = 0
    private var budget = 6_000_000
    private var baseRTT = 1.0
    private var window = 6
    private var lastChange = 0.0
    private let key: SymmetricKey
    private let socket: URLSessionWebSocketTask
    private let fail: (Error) -> Void
    private let firstAck: () -> Void
    private var acknowledged = false
    private let slots = DispatchSemaphore(value:2)

    init(key: SymmetricKey, socket: URLSessionWebSocketTask, fail: @escaping (Error) -> Void, firstAck: @escaping () -> Void) {
        self.key = key
        self.socket = socket
        self.fail = fail
        self.firstAck = firstAck
    }

    func feedback() {
        socket.receive { [weak self] response in
            guard let self = self else { return }
            switch response {
            case .failure(let error): self.fail(error)
            case .success(let message):
                if case .data(let ack) = message {
                    var report = false
                    self.lock.lock()
                    if ack.count == 1 {
                        self.refresh = true
                        self.flight.removeAll()
                        self.window = 6
                        self.baseRTT = 1.0
                    } else if let t = self.flight.removeValue(forKey:ack) {
                        report = !self.acknowledged
                        self.acknowledged = true
                        let now = ProcessInfo.processInfo.systemUptime
                        let rtt = now-t
                        // Track propagation separately from excess queueing delay.
                        self.baseRTT = min(rtt,self.baseRTT + 0.00001)
                        let extra = rtt-self.baseRTT
                        self.window = max(3,min(48,Int(ceil(self.baseRTT*60))+2))
                        if now-self.lastChange > 0.5 {
                            if extra > 0.045 { self.budget = max(900000,self.budget*3/4) }
                            if extra < 0.015 { self.budget = min(6000000,self.budget+200000) }
                            self.lastChange = now
                        }
                    }
                    self.lock.unlock()
                    if report { self.firstAck() }
                }
                self.feedback()
            }
        }
    }

    private func create(_ w:Int, _ h:Int) -> VTCompressionSession? {
        var result: VTCompressionSession?
        let attrs = [kCVPixelBufferPixelFormatTypeKey:kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange] as CFDictionary
        let status = VTCompressionSessionCreate(allocator:nil,width:Int32(w),height:Int32(h),
            codecType:kCMVideoCodecType_H264,encoderSpecification:nil,imageBufferAttributes:attrs,
            compressedDataAllocator:nil,outputCallback:nil,refcon:nil,compressionSessionOut:&result)
        guard status == noErr, let s = result else {
            fail(NSError(domain:"VideoToolbox",code:Int(status)))
            return nil
        }
        VTSessionSetProperty(s,key:kVTCompressionPropertyKey_RealTime,value:kCFBooleanTrue)
        VTSessionSetProperty(s,key:kVTCompressionPropertyKey_AllowFrameReordering,value:kCFBooleanFalse)
        VTSessionSetProperty(s,key:kVTCompressionPropertyKey_ProfileLevel,value:kVTProfileLevel_H264_Baseline_AutoLevel)
        VTSessionSetProperty(s,key:kVTCompressionPropertyKey_ExpectedFrameRate,value:60 as NSNumber)
        VTSessionSetProperty(s,key:kVTCompressionPropertyKey_MaxKeyFrameInterval,value:60 as NSNumber)
        VTCompressionSessionPrepareToEncodeFrames(s)
        return s
    }

    func encode(_ part: CIImage, context: CIContext, time: CMTime) {
        let now = ProcessInfo.processInfo.systemUptime
        lock.lock()
        if flight.values.contains(where: { now-$0 > max(1.5,baseRTT*3) }) {
            flight.removeAll()
            refresh = true
        }
        let full = flight.count >= window
        let target = budget
        var sync = refresh || now-lastSync >= 1
        lock.unlock()
        guard !full, slots.wait(timeout:.now()) == .success else { return }
        var submitted = false
        defer { if !submitted { slots.signal() } }
        let w = max(64,Int(part.extent.width)/2*2)
        let h = max(64,Int(part.extent.height)/2*2)
        if dimensions != CGSize(width:w,height:h) {
            if let old = session { VTCompressionSessionInvalidate(old) }
            session = nil
            rate = 0
            dimensions = CGSize(width:w,height:h)
            sync = true
        }
        if session == nil { session = create(w,h) }
        guard let s = session, let pool = VTCompressionSessionGetPixelBufferPool(s) else { return }
        let bitrate = min(target,max(800000,w*h*7))
        if rate != bitrate {
            VTSessionSetProperty(s,key:kVTCompressionPropertyKey_AverageBitRate,value:bitrate as NSNumber)
            rate = bitrate
        }
        var output: CVPixelBuffer?
        guard CVPixelBufferPoolCreatePixelBuffer(nil,pool,&output) == 0, let buffer = output else { return }
        let frame = part.transformed(by:CGAffineTransform(scaleX:CGFloat(w)/part.extent.width,y:CGFloat(h)/part.extent.height))
        context.render(frame,to:buffer,bounds:CGRect(x:0,y:0,width:w,height:h),colorSpace:CGColorSpaceCreateDeviceRGB())
        let props = [kVTEncodeFrameOptionKey_ForceKeyFrame:sync] as CFDictionary
        if sync {
            lastSync = now
            lock.lock()
            refresh = false
            lock.unlock()
        }
        let status = VTCompressionSessionEncodeFrame(s,imageBuffer:buffer,presentationTimeStamp:time,
            duration:.invalid,frameProperties:props,infoFlagsOut:nil) { [weak self] status, _, sample in
            guard let self = self else { return }
            defer { self.slots.signal() }
            guard status == noErr, let sample = sample,
                  let packet = Self.annexB(sample,w,h),
                  let data = try? AES.GCM.seal(packet,using:self.key).combined else { return }
            self.lock.lock()
            self.flight[Data(data.prefix(12))] = ProcessInfo.processInfo.systemUptime
            self.lock.unlock()
            self.socket.send(.data(data)) { [weak self] error in
                if let error = error { self?.fail(error) }
            }
        }
        submitted = status == noErr
        if !submitted { fail(NSError(domain:"VideoToolbox",code:Int(status))) }
    }

    private static func annexB(_ sample: CMSampleBuffer,_ w:Int,_ h:Int) -> Data? {
        guard let format = CMSampleBufferGetFormatDescription(sample),
              let block = CMSampleBufferGetDataBuffer(sample) else { return nil }
        let tags = CMSampleBufferGetSampleAttachmentsArray(sample,createIfNecessary:false) as? [[String:Any]]
        let sync = tags?.first?[kCMSampleAttachmentKey_NotSync as String] as? Bool != true
        let start = Data([0,0,0,1])
        var out = Data([sync ? 1 : 0,UInt8(w>>8),UInt8(w&255),UInt8(h>>8),UInt8(h&255)])
        if sync {
            for i in 0...1 {
                var ptr: UnsafePointer<UInt8>?
                var size = 0
                guard CMVideoFormatDescriptionGetH264ParameterSetAtIndex(format,parameterSetIndex:i,
                    parameterSetPointerOut:&ptr,parameterSetSizeOut:&size,parameterSetCountOut:nil,
                    nalUnitHeaderLengthOut:nil) == noErr, let p = ptr else { return nil }
                out.append(start)
                out.append(p,count:size)
            }
        }
        let size = CMBlockBufferGetDataLength(block)
        var bytes = [UInt8](repeating:0,count:size)
        guard CMBlockBufferCopyDataBytes(block,atOffset:0,dataLength:size,destination:&bytes) == noErr else { return nil }
        var offset = 0
        while offset+4 <= size {
            let n = bytes[offset..<offset+4].reduce(0) { $0*256+Int($1) }
            offset += 4
            guard n > 0, offset+n <= size else { return nil }
            out.append(start)
            out.append(contentsOf:bytes[offset..<offset+n])
            offset += n
        }
        return out
    }

    deinit { if let s = session { VTCompressionSessionInvalidate(s) } }
}
