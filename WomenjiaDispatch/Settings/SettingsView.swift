import SwiftUI
import UIKit
import UniformTypeIdentifiers

/// 设置。上面几样老板自己会用到，技术上的都收在“家里人来设”里面
struct SettingsView: View {
    @Environment(AppModel.self) private var app
    @State private var path: [Page]

    enum Page: Hashable { case services, records, trash, family }

    init(opensFamily: Bool = false) {
        _path = State(initialValue: opensFamily ? [.family] : [])
    }

    var body: some View {
        NavigationStack(path: $path) {
            VStack(spacing: 0) {
                SheetTitle(title: "设置")
                ScrollView {
                    VStack(spacing: 16) {
                        textSize
                        speech
                        reminders
                        Card {
                            BigRow(icon: "list.bullet.rectangle", title: "服务项目和价格", detail: prices) { path.append(.services) }
                            BigRow(icon: "repeat", title: "固定客户", detail: "\(app.store.data.plans.count) 位") { app.ui.sheet = .plans }
                            BigRow(icon: "clock.arrow.circlepath", title: "谁改过什么", detail: "每一步都记着") { path.append(.records) }
                            BigRow(icon: "trash", title: "找回删掉的单", detail: "30 天内都能找回") { path.append(.trash) }
                        }
                        Card {
                            BigRow(icon: "wrench.and.screwdriver", title: "家里人来设", detail: "DeepSeek、电话、备份这些") { path.append(.family) }
                        }
                    }
                    .padding(20)
                }
            }
            .background(Theme.paper)
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: Page.self) { page in
                Group {
                    switch page {
                    case .services: ServicesPage()
                    case .records: RecordsPage()
                    case .trash: TrashPage()
                    case .family: FamilyPage()
                    }
                }
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) { Button("好了") { app.ui.sheet = nil } }
                }
            }
        }
    }

    private var prices: String {
        app.store.activeServices.map { service in
            service.price.map { "\(service.name) \(Fmt.number($0)) 元一\(service.unit.rawValue)" } ?? "\(service.name) 没定价"
        }
        .joined(separator: "，")
    }

    private var textSize: some View {
        Card(title: "字的大小") {
            HStack(spacing: 12) {
                ForEach(TextSize.allCases) { size in
                    let isOn = app.settings.textSize == size
                    Button { withAnimation(Motion.paper) { app.settings.textSize = size } } label: {
                        VStack(spacing: 6) {
                            Text("字").font(.title.weight(.bold)).dynamicTypeSize(size.value)
                            Text(verbatim: size.rawValue).font(.body.weight(.semibold))
                        }
                        .foregroundStyle(isOn ? Color.white : Theme.ink)
                        .frame(maxWidth: .infinity, minHeight: 104)
                        .background(isOn ? Theme.blueFill : Theme.press, in: .rect(cornerRadius: 18))
                        .contentShape(.rect)
                    }
                    .buttonStyle(PressStyle())
                }
            }
        }
    }

    private var speech: some View {
        @Bindable var settings = app.settings
        return Card(title: "说话") {
            Toggle("把回答念出来", isOn: $settings.speaksReplies)
            Toggle("念慢一点", isOn: $settings.speaksSlowly)
                .onChange(of: app.settings.speaksSlowly) { _, _ in app.reader.speak("以后就用这个速度念。") }
        }
        .font(.body.weight(.medium))
        .foregroundStyle(Theme.ink)
        .tint(Theme.greenFill)
    }

    private var reminders: some View {
        Card(title: "提醒") {
            if app.reminders.isOn {
                Label("提醒开着", systemImage: "bell.fill")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Theme.greenText)
            } else {
                BigButton(title: app.reminders.isRefused ? "到系统设置里打开提醒" : "打开提醒", icon: "bell") {
                    if app.reminders.isRefused {
                        if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
                    } else {
                        Task { await app.reminders.ask() }
                    }
                }
            }
            Text("上门前 1 小时还没派人、员工做完到点、每天傍晚看明天的单，都会响一下。不开这个 App 也会响。")
                .font(.body)
                .foregroundStyle(Theme.soft)
        }
    }
}

// MARK: 服务项目

private struct ServicesPage: View {
    @Environment(AppModel.self) private var app
    @State private var services: [Service] = []

    var body: some View {
        Form {
            ForEach($services) { $service in
                Section {
                    Toggle(isOn: $service.isActive) {
                        TextField("名字", text: $service.name).font(.title3.weight(.semibold))
                    }
                    .tint(Theme.greenFill)
                    if service.isActive {
                        Picker("怎么算", selection: $service.unit) {
                            ForEach(ServiceUnit.allCases) { unit in
                                Text(verbatim: "按" + unit.rawValue).tag(unit)
                            }
                        }
                        LabeledContent(service.unit == .hour ? "一个人一小时多少钱" : "一\(service.unit.rawValue)多少钱") {
                            TextField("没定就空着", value: $service.price, format: .number)
                                .keyboardType(.decimalPad)
                                .multilineTextAlignment(.trailing)
                        }
                        Stepper(value: $service.hours, in: 0.5...24, step: 0.5) {
                            Text(verbatim: "一般做 \(Fmt.number(service.hours)) 小时")
                        }
                    }
                }
            }
            Button("加一个项目", systemImage: "plus") {
                withAnimation(Motion.paper) { services.append(Service(name: "新项目")) }
            }
        }
        .navigationTitle("服务项目和价格")
        .onAppear { services = app.store.data.services }
        .onDisappear {
            let kept = services.filter { !$0.name.trimmed.isEmpty }
            if kept != app.store.data.services { app.store.save(kept) }
        }
    }
}

// MARK: 记录

private struct RecordsPage: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        List {
            if app.store.data.log.isEmpty { Text("还没有记录。") }
            ForEach(app.store.data.log.reversed()) { line in
                VStack(alignment: .leading, spacing: 3) {
                    Text(verbatim: line.text).font(.body.weight(.medium)).foregroundStyle(Theme.ink)
                    Text(verbatim: "\(Fmt.dayName(line.date)) \(Fmt.clock(line.date))，\(line.by)")
                        .font(.subheadline)
                        .foregroundStyle(Theme.soft)
                }
                .padding(.vertical, 4)
            }
        }
        .navigationTitle("谁改过什么")
    }
}

private struct TrashPage: View {
    @Environment(AppModel.self) private var app

    var body: some View {
        List {
            if app.store.trashed.isEmpty { Text("没有删掉的单。") }
            ForEach(app.store.trashed) { order in
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text(verbatim: "\(order.no) 号，\(order.customerName) \(order.place.text)")
                            .font(.body.weight(.medium))
                            .foregroundStyle(Theme.ink)
                        Text(verbatim: "\(Fmt.dayName(order.start)) \(Fmt.clock(order.start)) \(order.serviceName)")
                            .font(.subheadline)
                            .foregroundStyle(Theme.soft)
                    }
                    Spacer()
                    Button("找回") { withAnimation(Motion.paper) { app.store.untrash(order.id) } }
                        .font(.body.weight(.semibold))
                        .foregroundStyle(Theme.blue)
                        .buttonStyle(.borderless)
                        .frame(minHeight: 48)
                }
            }
        }
        .navigationTitle("找回删掉的单")
    }
}

// MARK: 家里人来设

private struct FamilyPage: View {
    @Environment(AppModel.self) private var app
    @State private var isTesting = false
    @State private var testResult = ""
    @State private var isPicking = false
    /// 这次是选云盘文件夹，还是选备份文件
    @State private var wantsFolder = false
    @State private var note = ""
    @State private var backupFile: URL?

    var body: some View {
        Form {
            deepSeek
            voice
            business
            backup
        }
        .navigationTitle("家里人来设")
        .onAppear { backupFile = app.store.exportFile() }
        .fileImporter(isPresented: $isPicking, allowedContentTypes: wantsFolder ? [.folder] : [.json]) { result in
            if wantsFolder { chooseFolder(result) } else { importBackup(result) }
        }
    }

    private var deepSeek: some View {
        @Bindable var settings = app.settings
        return Section {
            LabeledContent("Key") {
                SecureField("sk- 开头的那一串", text: $settings.apiKey)
                    .multilineTextAlignment(.trailing)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            }
            LabeledContent("接口地址") {
                TextField("https://api.deepseek.com", text: $settings.baseURL)
                    .multilineTextAlignment(.trailing)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)
            }
            LabeledContent("模型名") {
                TextField("deepseek-flash", text: $settings.model)
                    .multilineTextAlignment(.trailing)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            }
            Toggle("关闭思考模式，回答更快", isOn: $settings.skipsThinking)
            Button(isTesting ? "正在测试" : "测试连接") { test() }
                .disabled(isTesting || !app.settings.hasKey)
            if !testResult.isEmpty {
                Text(verbatim: testResult).foregroundStyle(Theme.soft)
            }
        } header: {
            Text("DeepSeek")
        } footer: {
            Text("Key 只存在这台 iPad 的钥匙串里，备份里没有。用别家的 DeepSeek 接口时，改地址和模型名就行，地址要 https 开头。")
        }
    }

    private var voice: some View {
        @Bindable var settings = app.settings
        return Section {
            Toggle("喊名字才执行", isOn: $settings.needsWakeWord)
            if app.settings.needsWakeWord {
                LabeledContent("名字") {
                    TextField("小家", text: $settings.wakeWord).multilineTextAlignment(.trailing)
                }
            }
        } header: {
            Text("一直开着麦克风时")
        } footer: {
            Text("刚按下麦克风、或刚回答完的 25 秒里不用喊名字，过了再说话要先喊，免得把旁边人的聊天当成命令。")
        }
    }

    private var business: some View {
        @Bindable var settings = app.settings
        return Section {
            LabeledContent("公司电话") {
                TextField("写在发给客户的话里", text: $settings.hotline)
                    .multilineTextAlignment(.trailing)
                    .keyboardType(.numbersAndPunctuation)
            }
        } header: {
            Text("发给客户的话")
        }
    }

    private var backup: some View {
        Section {
            Button(app.settings.hasCloudFolder ? "换一个云盘文件夹" : "选一个 iCloud 云盘文件夹", systemImage: "icloud") {
                wantsFolder = true
                isPicking = true
            }
            if app.settings.hasCloudFolder {
                cloudState
                Button("不往云盘放了", role: .destructive) {
                    CloudFolder.forget()
                    app.settings.hasCloudFolder = false
                }
            }
            if let backupFile {
                ShareLink(item: backupFile) { Label("现在导出一份", systemImage: "square.and.arrow.up") }
            }
            Button("从备份恢复", systemImage: "square.and.arrow.down") {
                wantsFolder = false
                isPicking = true
            }
            if !note.isEmpty {
                Text(verbatim: note).foregroundStyle(Theme.soft)
            }
        } header: {
            Text("备份")
        } footer: {
            Text("iPad 里每天自动留一份，保留 14 天。删掉 App 会连这些一起删，所以一定要选一个云盘文件夹。")
        }
    }

    @ViewBuilder
    private var cloudState: some View {
        if CloudFolder.badSince != nil {
            Label("最近没放进去，换一个文件夹试试", systemImage: "exclamationmark.triangle.fill").foregroundStyle(Theme.redText)
        } else if let last = CloudFolder.lastGood {
            Label("放好了，最近一次是\(Fmt.dayName(last)) \(Fmt.clock(last))", systemImage: "checkmark.circle.fill")
                .foregroundStyle(Theme.greenText)
        } else {
            Label("选好了，录了真单子就开始放", systemImage: "checkmark.circle.fill").foregroundStyle(Theme.greenText)
        }
    }

    private func test() {
        isTesting = true
        testResult = ""
        Task {
            defer { isTesting = false }
            do {
                let reply = try await app.settings.client.send(messages: [["role": "user", "content": "只回复两个字：在的"]])
                testResult = "连上了，它说：\(reply.text)"
            } catch {
                testResult = error.localizedDescription
            }
        }
    }

    private func chooseFolder(_ result: Result<URL, any Error>) {
        guard let url = try? result.get(), CloudFolder.remember(url) else {
            note = "这个文件夹用不了，换一个试试。"
            return
        }
        // 马上放一份试试，放不进去当场就知道
        app.store.flush()
        app.settings.hasCloudFolder = true
        note = CloudFolder.badSince == nil ? "以后每次改动都往“\(url.lastPathComponent)”里放一份，一天一个文件。" : ""
    }

    private func importBackup(_ result: Result<URL, any Error>) {
        do {
            let url = try result.get()
            let opened = url.startAccessingSecurityScopedResource()
            defer { if opened { url.stopAccessingSecurityScopedResource() } }
            try app.store.importFile(Data(contentsOf: url))
            app.ui.selectedOrderID = nil
            note = "恢复好了，共 \(app.store.data.orders.count) 张单子。选错了可以点“撤销”。"
        } catch {
            note = "这个文件读不出来，请选“我们家派单”开头的那个。"
        }
    }
}
