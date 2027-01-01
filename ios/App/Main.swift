import SwiftUI
import ReplayKit
import Network

@main struct Corner: App {
    var body: some Scene { WindowGroup { Setup() } }
}

struct PickerButton: UIViewRepresentable {
    func makeUIView(context: Context) -> RPSystemBroadcastPickerView {
        let v = RPSystemBroadcastPickerView()
        v.preferredExtension = "dev.corner.cast.upload"
        v.showsMicrophoneButton = false
        return v
    }
    func updateUIView(_ v: RPSystemBroadcastPickerView, context: Context) {}
}

struct Setup: View {
    @State private var remote = true
    @State private var host = ""
    @State private var key = ""
    @State private var rect = CGRect(x: 0, y: 0, width: 0.5, height: 0.5)
    @State private var wide = false
    @State private var ready = false
    @State private var probe: NWConnection?
    @State private var error = ""
    var body: some View {
        NavigationView {
            Form {
                Section("Kết nối Android") {
                    Toggle("Từ xa qua Internet", isOn: $remote)
                    if !remote {
                        TextField("IPv4 của Android", text: $host).keyboardType(.numbersAndPunctuation)
                    }
                    SecureField("Mã ghép nối 32 ký tự", text: $key).textInputAutocapitalization(.never).autocorrectionDisabled()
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
                    guard remote || IPv4Address(host) != nil, key.range(of:"^[a-fA-F0-9]{32}$",options:.regularExpression) != nil,
                          rect.width >= 0.02, rect.height >= 0.02,
                          let prefs = UserDefaults(suiteName:"group.dev.corner.cast") else {
                        error = "Kiểm tra IPv4, mã và kích thước vùng."
                        return
                    }
                    prefs.set(remote ? "remote" : host, forKey:"host")
                    prefs.set(key, forKey:"key")
                    prefs.set([rect.minX,rect.minY,rect.width,rect.height].map { Double($0) }, forKey:"crop")
                    prefs.set(wide, forKey:"wide")
                    prefs.synchronize()
                    error = ""
                    ready = true
                    guard !remote else { return }
                    probe?.cancel()
                    let c = NWConnection(host: NWEndpoint.Host(host), port: 49170, using:.udp)
                    probe = c
                    c.start(queue:.global())
                    c.send(content:Data([0]), completion:.contentProcessed { _ in c.cancel() })
                }
                Text(error).foregroundColor(.red)
                if ready {
                    HStack {
                        Text("Nhấn để phát vùng đã lưu")
                        PickerButton().frame(width:54,height:54).background(Color.white).cornerRadius(12)
                    }
                }
            }.navigationTitle("CornerCast")
            .onChange(of: rect) { _ in ready = false }
            .onChange(of: wide) { _ in ready = false }
            .onChange(of: key) { _ in ready = false }
            .onChange(of: remote) { _ in ready = false }
            .onChange(of: host) { _ in ready = false }
        }
    }
}
