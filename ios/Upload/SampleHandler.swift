import ImageIO
import ReplayKit
import Network
import CryptoKit
import CoreImage

final class SampleHandler: RPBroadcastSampleHandler {
    private let context = CIContext(options:[.cacheIntermediates:false])
    private let slot = DispatchSemaphore(value:1)
    private var last = 0.0
    private var crop = CGRect.zero
    private var wide = false
    private var key: SymmetricKey?
    private var connection: NWConnection?

    override func broadcastStarted(withSetupInfo setupInfo: [String:NSObject]?) {
        guard let p = UserDefaults(suiteName:"group.dev.corner.cast"),
              let host = p.string(forKey:"host"), let hex = p.string(forKey:"key"),
              let a = p.array(forKey:"crop") as? [Double], a.count == 4 else {
            finishBroadcastWithError(NSError(domain:"CornerCast",code:1,userInfo:[NSLocalizedDescriptionKey:"Mở CornerCast và lưu vùng trước khi phát."]))
            return
        }
        let bytes = stride(from:0,to:hex.count,by:2).compactMap { UInt8(hex.dropFirst($0).prefix(2),radix:16) }
        guard bytes.count == 16 else { return }
        key = SymmetricKey(data:Data(bytes))
        crop = CGRect(x:a[0],y:a[1],width:a[2],height:a[3])
        wide = p.bool(forKey:"wide")
        let tcp = NWProtocolTCP.Options()
        tcp.noDelay = true
        let c = NWConnection(host:NWEndpoint.Host(host),port:49170,using:NWParameters(tls:nil,tcp:tcp))
        connection = c
        c.stateUpdateHandler = { [weak self] state in
            if case .failed(let e) = state { self?.finishBroadcastWithError(e) }
        }
        c.start(queue:.global(qos:.userInteractive))
    }

    override func processSampleBuffer(_ sampleBuffer: CMSampleBuffer, with type: RPSampleBufferType) {
        let now = ProcessInfo.processInfo.systemUptime
        guard type == .video, now-last >= 0.032, let c = connection, case .ready = c.state,
              let key = key, let buffer = CMSampleBufferGetImageBuffer(sampleBuffer),
              slot.wait(timeout:.now()) == .success else { return }
        last = now
        var sent = false
        defer { if !sent { slot.signal() } }
        let tag = CMGetAttachment(sampleBuffer,key:RPVideoSampleOrientationKey as CFString,attachmentModeOut:nil) as? NSNumber
        let image = CIImage(cvPixelBuffer:buffer).oriented(forExifOrientation:tag?.int32Value ?? 1)
        let e = image.extent
        guard (e.width > e.height) == wide else { return }
        let area = CGRect(x:e.minX+ceil(crop.minX*e.width),y:e.minY+ceil((1-crop.maxY)*e.height),
                          width:floor(crop.width*e.width)-1,height:floor(crop.height*e.height)-1)
        let scale = min(1,960/max(area.width,area.height))
        let part = image.cropped(to:area).transformed(by:CGAffineTransform(translationX:-area.minX,y:-area.minY))
            .transformed(by:CGAffineTransform(scaleX:scale,y:scale))
        let quality = CIImageRepresentationOption(rawValue:kCGImageDestinationLossyCompressionQuality as String)
        guard let jpeg = context.jpegRepresentation(of:part,colorSpace:CGColorSpaceCreateDeviceRGB(),options:[quality:0.67]),
              let data = try? AES.GCM.seal(jpeg,using:key).combined else { return }
        var count = UInt32(data.count).bigEndian
        var packet = Data(bytes:&count,count:4)
        packet.append(data)
        sent = true
        c.send(content:packet,completion:.contentProcessed { [weak self] error in
            self?.slot.signal()
            if let error = error { self?.finishBroadcastWithError(error) }
        })
    }

    override func broadcastFinished() { connection?.cancel() }
}
