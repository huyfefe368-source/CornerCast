import SwiftUI
import ReplayKit
import Network

@main struct Launch {
    static func main() {
        if CommandLine.arguments.contains("-hud") { RunHUD() }
        else { Corner.main() }
    }
}
struct Corner: App {
    var body: some Scene { WindowGroup { Setup() } }
}

struct PickerButton: UIViewRepresentable {
    func makeUIView(context: Context) -> RPSystemBroadcastPickerView {
        let v = RPSystemBroadcastPickerView(frame: CGRect(x:0,y:0,width:54,height:54))
        v.preferredExtension = "dev.corner.cast.upload"
        v.showsMicrophoneButton = false
        return v
    }
    func updateUIView(_ v: RPSystemBroadcastPickerView, context: Context) {}
}

struct Setup: View {
    @State private var remote = true
    @State private var host = ""
    @State private var key = UUID().uuidString.replacingOccurrences(of:"-",with:"").lowercased()
    @State private var rect = CGRect(x: 0, y: 0, width: 0.5, height: 0.5)
    @State private var wide = false
    @State private var ready = false
    @State private var probe: NWConnection?
    @State private var error = ""
    @State private var broadcastStatus = ""
    private let statusUpdates = Timer.publish(every: 1, on: .main, in: .common).autoconnect()
    var body: some View {
        NavigationView {
            Form {
                Section("Phát từ iPhone → Android") {
                    Toggle("Từ xa qua Internet", isOn: $remote)
                    if !remote {
                        TextField("IPv4 của Android", text: $host).keyboardType(.numbersAndPunctuation)
                    }
                    TextField("Nhập mã phát tùy ý", text: $key).textInputAutocapitalization(.never).autocorrectionDisabled()
                    HStack {
                        Button("Sao chép mã") { UIPasteboard.general.string = key }
                        Spacer()
                        Button("Mã mới") { key = UUID().uuidString.replacingOccurrences(of:"-",with:"").lowercased() }
                    }.buttonStyle(.borderless)
                }
                Section("Kéo từ góc này đến góc kia để chọn vùng") {
                    Toggle("Màn hình ngang", isOn: $wide)
                    let ratio = UIScreen.main.nativeBounds.width / UIScreen.main.nativeBounds.height
                    GeometryReader { geo in
                        let w = geo.size.width, h = geo.size.height
                        ZStack(alignment: .topLeading) {
                            Color.indigo.opacity(0.14)
                            Rectangle().fill(Color.teal.opacity(0.6))
                                .frame(width: w * rect.width, height: h * rect.height)
                                .offset(x: w * rect.minX, y: h * rect.minY)
                        }.contentShape(Rectangle()).gesture(DragGesture(minimumDistance: 2).onChanged { d in
                            let a = d.startLocation, b = d.location
                            rect = CGRect(x: a.x/w, y: a.y/h, width: (b.x-a.x)/w, height: (b.y-a.y)/h)
                                .standardized.intersection(CGRect(x: 0,y: 0,width: 1,height: 1))
                        })
                    }.aspectRatio(wide ? 1/ratio : ratio, contentMode: .fit)
                        .frame(maxWidth: .infinity, maxHeight: 260)
                    HStack {
                        ForEach(0..<4) { i in
                            Button(["↖","↗","↙","↘"][i]) {
                                rect = CGRect(x: CGFloat(i%2)/2,y: CGFloat(i/2)/2,width: 0.5,height: 0.5)
                            }
                            Spacer()
                        }
                        Button("Toàn bộ") { rect = CGRect(x:0,y:0,width:1,height:1) }
                    }.buttonStyle(.borderless)
                }
                Button("Lưu vùng và chuẩn bị phát") {
                    guard remote || IPv4Address(host) != nil, !key.isEmpty,
                          rect.width >= 0.02, rect.height >= 0.02 else {
                        error = "Kiểm tra IPv4, mã và kích thước vùng."
                        return
                    }
                    guard let url = CastDirectory() else {
                        error = "Chưa tìm thấy bộ nhớ của tiện ích ReplayKit. Kiểm tra CornerCast có trong danh sách Ghi màn hình."
                        return
                    }
                    let settings: [String:Any] = ["host":remote ? "remote" : host,
                        "key":CastKey(key), "crop":[rect.minX,rect.minY,rect.width,rect.height].map { Double($0) }]
                    do {
                        let bytes = try PropertyListSerialization.data(fromPropertyList:settings,format:.binary,options:0)
                        try FileManager.default.createDirectory(at:url,withIntermediateDirectories:true,
                                                                attributes:[.posixPermissions:0o700])
                        let settingsFile = url.appendingPathComponent("cast.plist")
                        try bytes.write(to:settingsFile,options:[.atomic,.completeFileProtectionUntilFirstUserAuthentication])
                        try FileManager.default.setAttributes([.posixPermissions:0o600],ofItemAtPath:settingsFile.path)
                    } catch let issue {
                        error = "Chưa lưu được vùng phát · " + issue.localizedDescription
                        return
                    }
                    SetCrop(rect)
                    if !UIScreen.main.isCaptured {
                        broadcastStatus = "Đã lưu. Hãy bắt đầu phát bằng ReplayKit."
                        try? broadcastStatus.write(to:url.appendingPathComponent("status.txt"),atomically:true,encoding:.utf8)
                    }
                    error = ""
                    ready = true
                    guard !remote else { return }
                    probe?.cancel()
                    let c = NWConnection(host: NWEndpoint.Host(host), port: 49170, using:.udp)
                    probe = c
                    c.start(queue:.global())
                    c.send(content:Data([0]), completion:.contentProcessed { _ in c.cancel() })
                }
                if !error.isEmpty { Text(error).foregroundColor(.red) }
                Button("Bật nút nổi chỉnh vùng") {
                    let result = StartHUD()
                    if result != 0 { error = "Lỗi HUD #"+String(result) }
                }
                Button("Tắt nút nổi") { StopHUD() }
                if !broadcastStatus.isEmpty { Text(broadcastStatus).foregroundColor(.secondary) }
                if ready {
                    Text("Nếu nút phát không mở, nhấn giữ Ghi màn hình trong Trung tâm điều khiển và chọn CornerCast.")
                    HStack {
                        Text("Bắt đầu phát")
                        PickerButton().frame(width:54,height:54).environment(\.colorScheme,.light).background(Color.white).cornerRadius(12)
                    }
                }
            }.navigationTitle("CornerCast")
            .onReceive(statusUpdates) { _ in
                if let url = CastDirectory(),
                   let status = try? String(contentsOf:url.appendingPathComponent("status.txt"),encoding:.utf8) {
                    broadcastStatus = status
                }
            }
            .onChange(of: rect) { _ in ready = false }
            .onChange(of: wide) { _ in ready = false }
            .onChange(of: key) { _ in ready = false }
            .onChange(of: remote) { _ in ready = false }
            .onChange(of: host) { _ in ready = false }
        }
    }
}
