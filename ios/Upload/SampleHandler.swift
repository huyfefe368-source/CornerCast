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
    private var settingsDirectory: URL?
    private var interfaceOrientation = 0
    private var rotation = 0
    private var checked = 0.0
    private var key: SymmetricKey?
    private var encoder: Encoder?
    private var socket: URLSessionWebSocketTask?
    private var session: URLSession?
    private var connection: NWConnection?
    private var hasFrames = false

    private func status(_ message: String) {
        guard let url = CastDirectory()?.appendingPathComponent("status.txt") else { return }
        try? message.write(to:url,atomically:true,encoding:.utf8)
    }

    private func fail(_ error: Error) {
        status("Lỗi phát · " + error.localizedDescription)
        finishBroadcastWithError(error)
    }

    private func failSetup(_ code: Int, _ message: String) {
        fail(NSError(domain:"CornerCast",code:code,userInfo:[NSLocalizedDescriptionKey:message]))
    }

    override func broadcastStarted(withSetupInfo setupInfo: [String:NSObject]?) {
        status("ReplayKit đã mở. Đang đọc cấu hình.")
        guard let url = CastDirectory() else {
            failSetup(1,"ReplayKit chưa xác định được thư mục dữ liệu tiện ích.")
            return
        }

        let data: Data
        do {
            data = try Data(contentsOf:url.appendingPathComponent("cast.plist"))
        } catch let error as NSError {
            if error.domain == NSCocoaErrorDomain && error.code == NSFileReadNoSuchFileError {
                failSetup(2,"Chưa có vùng đã lưu. Mở CornerCast, nhập mã và nhấn Lưu vùng.")
            } else {
                failSetup(3,"ReplayKit không đọc được vùng phát (" + error.domain + " " + String(error.code) + ").")
            }
            return
        }
        guard let p = (try? PropertyListSerialization.propertyList(from:data,format:nil)) as? [String:Any],
              let host = p["host"] as? String, let bytes = p["key"] as? Data, bytes.count == 16,
              let a = p["crop"] as? [Double], a.count == 4,
              a.allSatisfy({ $0.isFinite }), a[2] > 0, a[3] > 0,
              CGRect(x:0,y:0,width:1,height:1).contains(CGRect(x:a[0],y:a[1],width:a[2],height:a[3])) else {
            failSetup(4,"Vùng phát đã lưu không hợp lệ. Chọn lại vùng trong CornerCast.")
            return
        }
        key = SymmetricKey(data:bytes)
        crop = CGRect(x:a[0],y:a[1],width:a[2],height:a[3])
        settingsDirectory = url
        if host == "remote" {
            let config = URLSessionConfiguration.ephemeral
            config.timeoutIntervalForRequest = 20
            config.timeoutIntervalForResource = 86400
            let session = URLSession(configuration:config)
            self.session = session
            let ws = session.webSocketTask(with: URL(string:"wss://125-253-114-239.sslip.io/cornercast/v1")!)
            ws.maximumMessageSize = 64
            ws.resume()
            status("Đang mở kết nối tới VPS.")
            var hello = Data([1])
            hello.append(contentsOf: SHA256.hash(data:Data(bytes)))
            ws.send(.data(hello)) { [weak self] error in
                if let error = error { self?.fail(error) }
            }
            encoder = Encoder(key:SymmetricKey(data:Data(bytes)), socket:ws) { [weak self] error in
                self?.fail(error)
            } firstAck: { [weak self] in
                self?.status("Android đã nhận dữ liệu hình.")
            }
            encoder?.feedback()
            socket = ws
            return
        }
        let tcp = NWProtocolTCP.Options()
        tcp.noDelay = true
        let c = NWConnection(host:NWEndpoint.Host(host),port:49170,using:NWParameters(tls:nil,tcp:tcp))
        connection = c
        c.stateUpdateHandler = { [weak self] state in
            if case .failed(let e) = state { self?.fail(e) }
        }
        c.start(queue:.global(qos:.userInteractive))
    }

    override func processSampleBuffer(_ sampleBuffer: CMSampleBuffer, with type: RPSampleBufferType) {
        let now = ProcessInfo.processInfo.systemUptime
        guard type == .video, now-last >= (socket == nil ? 0.032 : 0.015),
              socket != nil || connection?.state == .ready,
              let key = key, let buffer = CMSampleBufferGetImageBuffer(sampleBuffer),
              slot.wait(timeout:.now()) == .success else { return }
        last = now
        if !hasFrames {
            hasFrames = true
            status("ReplayKit đã có hình. Đang gửi.")
        }
        var sent = false
        defer { if !sent { slot.signal() } }
        if now-checked > 0.15, let directory = settingsDirectory {
            checked = now
            _ = ReadCastRegion(directory, &crop, &rotation)
            interfaceOrientation = ReadCastOrientation(directory)
        }
        let tag = CMGetAttachment(sampleBuffer,key:RPVideoSampleOrientationKey as CFString,attachmentModeOut:nil) as? NSNumber
        let raw = CIImage(cvPixelBuffer:buffer)
        let orientation = FrameOrientation(raw.extent.width > raw.extent.height, tag?.int32Value ?? 1, Int32(interfaceOrientation))
        var image = raw.oriented(forExifOrientation:orientation)
        if rotation != 0 {
            let corrections: [Int32] = [1,6,3,8]
            image = image.oriented(forExifOrientation:corrections[rotation])
        }
        let e = image.extent
        let left = ceil(e.minX + crop.minX*e.width)
        let right = floor(e.minX + crop.maxX*e.width)
        let bottom = ceil(e.minY + (1-crop.maxY)*e.height)
        let top = floor(e.minY + (1-crop.minY)*e.height)
        guard right > left, top > bottom else { return }
        let area = CGRect(x:left,y:bottom,width:right-left,height:top-bottom)
        let scale = min(1,(socket == nil ? 960 : 1280)/max(area.width,area.height))
        let part = image.cropped(to:area).transformed(by:CGAffineTransform(translationX:-area.minX,y:-area.minY))
            .transformed(by:CGAffineTransform(scaleX:scale,y:scale))
        if let encoder = encoder {
            encoder.encode(part,context:context,time:CMSampleBufferGetPresentationTimeStamp(sampleBuffer))
            return
        }
        let quality = CIImageRepresentationOption(rawValue:kCGImageDestinationLossyCompressionQuality as String)
        guard let jpeg = context.jpegRepresentation(of:part,colorSpace:CGColorSpaceCreateDeviceRGB(),options:[quality:0.67]),
              let data = try? AES.GCM.seal(jpeg,using:key).combined else { return }
        guard let c = connection else { return }
        var count = UInt32(data.count).bigEndian
        var packet = Data(bytes:&count,count:4)
        packet.append(data)
        sent = true
        c.send(content:packet,completion:.contentProcessed { [weak self] error in
            self?.slot.signal()
            if let error = error { self?.fail(error) }
        })
    }

    override func broadcastFinished() {
        status("Đã dừng phát.")
        connection?.cancel()
        socket?.cancel(with:.normalClosure, reason:nil)
        session?.invalidateAndCancel()
    }
}
