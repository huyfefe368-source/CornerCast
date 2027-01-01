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
    private var encoder: Encoder?
    private var socket: URLSessionWebSocketTask?
    private var session: URLSession?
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
        if host == "remote" {
            let config = URLSessionConfiguration.ephemeral
            config.timeoutIntervalForRequest = 20
            config.timeoutIntervalForResource = 86400
            let session = URLSession(configuration:config)
            self.session = session
            let ws = session.webSocketTask(with: URL(string:"wss://125-253-114-239.sslip.io/cornercast/v1")!)
            ws.maximumMessageSize = 64
            ws.resume()
            var hello = Data([1])
            hello.append(contentsOf: SHA256.hash(data:Data(bytes)))
            ws.send(.data(hello)) { [weak self] error in
                if let error = error { self?.finishBroadcastWithError(error) }
            }
            encoder = Encoder(key:SymmetricKey(data:Data(bytes)), socket:ws) { [weak self] error in
                self?.finishBroadcastWithError(error)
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
            if case .failed(let e) = state { self?.finishBroadcastWithError(e) }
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
        var sent = false
        defer { if !sent { slot.signal() } }
        let tag = CMGetAttachment(sampleBuffer,key:RPVideoSampleOrientationKey as CFString,attachmentModeOut:nil) as? NSNumber
        let image = CIImage(cvPixelBuffer:buffer).oriented(forExifOrientation:tag?.int32Value ?? 1)
        let e = image.extent
        guard (e.width > e.height) == wide else { return }
        let area = CGRect(x:e.minX+ceil(crop.minX*e.width),y:e.minY+ceil((1-crop.maxY)*e.height),
                          width:floor(crop.width*e.width)-1,height:floor(crop.height*e.height)-1)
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
            if let error = error { self?.finishBroadcastWithError(error) }
        })
    }

    override func broadcastFinished() {
        connection?.cancel()
        socket?.cancel(with:.normalClosure, reason:nil)
        session?.invalidateAndCancel()
    }
}
