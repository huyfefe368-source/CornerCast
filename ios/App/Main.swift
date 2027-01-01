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
    @State private var rotation = 0
    @State private var originalRegion: CGRect?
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
                Section("Vùng phát") {
                    Toggle("Màn hình ngang", isOn: $wide)
                    let ratio = UIScreen.main.nativeBounds.width / UIScreen.main.nativeBounds.height
                    GeometryReader { geo in
                        let w = geo.size.width, h = geo.size.height
                        ZStack(alignment: .topLeading) {
                            Color.indigo.opacity(0.14)
                            Rectangle().fill(Color.teal.opacity(0.35))
                                .overlay(Rectangle().strokeBorder(Color.teal,lineWidth:2))
                                .frame(width: w * rect.width, height: h * rect.height)
                                .offset(x: w * rect.minX, y: h * rect.minY)
                            ForEach(0..<4) { corner in
                                Circle().fill(Color.teal)
                                    .overlay(Circle().strokeBorder(.white,lineWidth:2))
                                    .frame(width:14,height:14)
                                    .position(x:w * (corner%2 == 0 ? rect.minX : rect.maxX),
                                              y:h * (corner/2 == 0 ? rect.minY : rect.maxY))
                            }
                        }.contentShape(Rectangle()).gesture(DragGesture(minimumDistance: 4).onChanged { d in
                            let initial = originalRegion ?? rect
                            if originalRegion == nil { originalRegion = initial }
                            editRegion(initial, drag:d, size:geo.size)
                        }.onEnded { _ in originalRegion = nil })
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
                    Button("Xoay đầu ra " + String(rotation*90) + "° ↻") {
                        rotation = (rotation+1)%4
                    }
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
                    guard SaveCastRegion(rect,rotation) else {
                        error = "Chưa lưu được vùng chỉnh trên màn hình."
                        return
                    }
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
            .onAppear {
                if let directory = CastDirectory() {
                    var savedRect = rect
                    var savedRotation = rotation
                    if ReadCastRegion(directory,&savedRect,&savedRotation) {
                        rect = savedRect
                        rotation = savedRotation
                    }
                }
            }
            .onChange(of: rotation) { _ in ready = false }
            .onChange(of: rect) { _ in ready = false }
            .onChange(of: wide) { _ in ready = false }
            .onChange(of: key) { _ in ready = false }
            .onChange(of: remote) { _ in ready = false }
            .onChange(of: host) { _ in ready = false }
        }
    }
}


// Both handles and the filled preview share the same coordinate space.
private extension Setup {
    func editRegion(_ original: CGRect, drag: DragGesture.Value, size: CGSize) {
        guard size.width > 0, size.height > 0 else { return }
        func clamp(_ value: CGFloat, _ low: CGFloat, _ high: CGFloat) -> CGFloat {
            min(high,max(low,value))
        }

        let start = CGPoint(x:drag.startLocation.x/size.width,y:drag.startLocation.y/size.height)
        let dx = drag.translation.width/size.width
        let dy = drag.translation.height/size.height
        var left = original.minX, right = original.maxX
        var top = original.minY, bottom = original.maxY
        let horizontal = abs(drag.startLocation.x-left*size.width) <= 22 ? -1 :
            (abs(drag.startLocation.x-right*size.width) <= 22 ? 1 : 0)
        let vertical = abs(drag.startLocation.y-top*size.height) <= 22 ? -1 :
            (abs(drag.startLocation.y-bottom*size.height) <= 22 ? 1 : 0)
        if horizontal != 0 && vertical != 0 {
            let minWidth = min(original.width,0.04), minHeight = min(original.height,0.04)
            if horizontal < 0 { left = clamp(left+dx,0,right-minWidth) }
            else { right = clamp(right+dx,left+minWidth,1) }
            if vertical < 0 { top = clamp(top+dy,0,bottom-minHeight) }
            else { bottom = clamp(bottom+dy,top+minHeight,1) }
            rect = CGRect(x:left,y:top,width:right-left,height:bottom-top)
        } else if original.contains(start) {
            rect.origin = CGPoint(x:clamp(left+dx,0,1-original.width),y:clamp(top+dy,0,1-original.height))
        } else {
            let x = clamp(drag.location.x/size.width,0,1), y = clamp(drag.location.y/size.height,0,1)
            let area = CGRect(x:min(start.x,x),y:min(start.y,y),width:abs(x-start.x),height:abs(y-start.y))
            if area.width >= 0.04 && area.height >= 0.04 { rect = area }
        }
    }
}
