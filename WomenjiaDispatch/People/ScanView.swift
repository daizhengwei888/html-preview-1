import PhotosUI
import SwiftUI
import UIKit

/// 从本子上认出来的一行
struct ScannedPerson: Identifiable {
    let id = UUID()
    var isStaff: Bool
    var name: String
    var phone: String
    var address: String
    var room: String
    var note: String
    var isChosen = true
}

/// 给纸质本子拍张照，AI 认成一条条资料，核对后导入
struct ScanView: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss
    @State private var picked: PhotosPickerItem?
    @State private var showsCamera = false
    @State private var isReading = false
    @State private var people: [ScannedPerson] = []
    @State private var problem = ""
    @State private var asksToLeave = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    if UIImagePickerController.isSourceTypeAvailable(.camera) {
                        Button("拍一页本子", systemImage: "camera") { showsCamera = true }
                    }
                    PhotosPicker(selection: $picked, matching: .images) {
                        Label("从相册选一张", systemImage: "photo")
                    }
                } footer: {
                    Text("照片会发给 DeepSeek 识别。一次拍一页，字要清楚，光线要够。")
                }
                .disabled(isReading)

                if isReading {
                    Section {
                        HStack(spacing: 12) {
                            ProgressView()
                            Text("正在认字，一页大约要十几秒")
                        }
                    }
                }
                if !problem.isEmpty {
                    Section { Text(verbatim: problem).foregroundStyle(Theme.redText) }
                }
                if !people.isEmpty { results }
            }
            .navigationTitle("拍本子录入")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关掉") { if people.isEmpty { dismiss() } else { asksToLeave = true } }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("导入 \(String(chosenCount)) 条") { importChosen() }
                        .disabled(chosenCount == 0)
                }
            }
            .interactiveDismissDisabled(!people.isEmpty)
            .bigAsk("认出来的还没导入", keep: "接着核对", go: "不要了", isShown: $asksToLeave) { dismiss() }
            .fullScreenCover(isPresented: $showsCamera) {
                CameraPicker { image in read(image) }
                    .ignoresSafeArea()
            }
            .onChange(of: picked) { _, item in
                guard let item else { return }
                Task {
                    if let bytes = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: bytes) {
                        read(image)
                    } else {
                        problem = "这张照片打不开，换一张试试。"
                    }
                    picked = nil
                }
            }
        }
    }

    private var chosenCount: Int { people.filter(\.isChosen).count }

    private var results: some View {
        Section {
            ForEach($people) { $person in
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Toggle("导入这条", isOn: $person.isChosen).labelsHidden()
                        Picker("类别", selection: $person.isStaff) {
                            Text("员工").tag(true)
                            Text("客户").tag(false)
                        }
                        .pickerStyle(.segmented)
                        .frame(width: 130)
                        TextField("名字", text: $person.name)
                            .font(.headline)
                    }
                    TextField("电话", text: $person.phone).keyboardType(.phonePad)
                    if !person.isStaff {
                        TextField("小区、路名", text: $person.address)
                        TextField("楼栋、单元、房号", text: $person.room)
                    }
                    TextField("备注", text: $person.note)
                }
                .padding(.vertical, 6)
                .opacity(person.isChosen ? 1 : 0.45)
            }
        } header: {
            Text("核对一下再导入")
        } footer: {
            Text("电话最容易认错，请对着本子看一遍。")
        }
    }

    private func read(_ image: UIImage) {
        guard app.settings.hasKey else {
            problem = "还差一步：到“设置”的“家里人来设”里填好 DeepSeek 的 Key。"
            return
        }
        guard let jpeg = image.upright(maxSide: 1800).jpegData(compressionQuality: 0.75) else {
            problem = "这张照片处理不了，换一张试试。"
            return
        }
        problem = ""
        isReading = true
        Task {
            defer { isReading = false }
            do {
                let found = try await app.settings.client.readNotebook(jpeg)
                people.append(contentsOf: found)
                if found.isEmpty { problem = "这一页没认出名字和电话，换个角度再拍一张。" }
            } catch {
                problem = error.localizedDescription
            }
        }
    }

    private func importChosen() {
        let chosen = people.filter { $0.isChosen && !$0.name.trimmed.isEmpty }
        app.store.change("导入 \(chosen.count) 条资料") { data in
            for person in chosen {
                let name = person.name.trimmed
                let phone = person.phone.trimmed
                if person.isStaff {
                    let exists = data.staff.contains { $0.name == name && ($0.phone == phone || phone.isEmpty) }
                    if !exists { data.staff.append(Staff(name: name, phone: phone, note: person.note.trimmed)) }
                } else {
                    let place = Place(text: person.address.trimmed, room: person.room.trimmed)
                    let exists = data.customers.contains { $0.name == name && $0.phone == phone && $0.place.text == place.text }
                    if !exists {
                        data.customers.append(Customer(name: name, phone: phone, place: place, note: person.note.trimmed))
                    }
                }
            }
        }
        app.ui.say("导入了 \(chosen.count) 条资料", undo: true)
        dismiss()
    }
}

private struct CameraPicker: UIViewControllerRepresentable {
    let onPhoto: (UIImage) -> Void
    @Environment(\.dismiss) private var dismiss

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let controller = UIImagePickerController()
        controller.sourceType = .camera
        controller.delegate = context.coordinator
        return controller
    }

    func updateUIViewController(_ controller: UIImagePickerController, context: Context) {}

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        private let parent: CameraPicker

        init(_ parent: CameraPicker) { self.parent = parent }

        func imagePickerController(
            _ picker: UIImagePickerController,
            didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]
        ) {
            if let image = info[.originalImage] as? UIImage { parent.onPhoto(image) }
            parent.dismiss()
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            parent.dismiss()
        }
    }
}

extension UIImage {
    /// 摆正方向并缩小，识别更准，也省流量
    func upright(maxSide: CGFloat) -> UIImage {
        let scale = min(1, maxSide / max(size.width, size.height))
        let target = CGSize(width: size.width * scale, height: size.height * scale)
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        return UIGraphicsImageRenderer(size: target, format: format).image { _ in
            draw(in: CGRect(origin: .zero, size: target))
        }
    }
}
