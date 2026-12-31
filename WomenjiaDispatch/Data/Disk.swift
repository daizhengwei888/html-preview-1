import Foundation

/// 存盘放在后台排队做，界面不会因为存盘卡一下。
final class Disk: @unchecked Sendable {
    private let queue = DispatchQueue(label: "cn.womenjia.dispatch.disk", qos: .utility)
    private let lock = NSLock()
    private var newest = 0

    let folder: URL
    var file: URL { folder.appending(path: "我们家派单数据.json") }
    var backups: URL { folder.appending(path: "每日备份", directoryHint: .isDirectory) }

    init(folder: URL) { self.folder = folder }

    /// 连着改很多次时，只写最后一次
    func save(_ data: AppData, done: @escaping @Sendable (String?) -> Void) {
        let ticket = lock.withLock {
            newest += 1
            return newest
        }
        queue.async { [self] in
            let isLatest = lock.withLock { ticket == newest }
            guard isLatest else { return }
            done(write(data))
        }
    }

    /// 切到后台前要写完再走
    @discardableResult
    func saveNow(_ data: AppData) -> String? {
        lock.withLock { newest += 1 }
        return queue.sync { write(data) }
    }

    private func write(_ data: AppData) -> String? {
        do {
            let bytes = try Self.encode(data)
            try bytes.write(to: file, options: .atomic)
            if !data.isSample { try backUp(bytes) }
            return nil
        } catch {
            return "没存上，先别关 App。看看 iPad 是不是空间满了。"
        }
    }

    /// 每天一份，留最近 14 天。选过云盘文件夹的，再往那里放一份。
    private func backUp(_ bytes: Data) throws {
        let manager = FileManager.default
        try manager.createDirectory(at: backups, withIntermediateDirectories: true)
        let name = Fmt.machineDay(Date()) + ".json"
        try bytes.write(to: backups.appending(path: name), options: .atomic)
        let files = try manager.contentsOfDirectory(at: backups, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "json" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        for old in files.dropLast(14) { try? manager.removeItem(at: old) }
        CloudFolder.put(bytes, name: "我们家派单-" + name)
    }

    static func encode(_ data: AppData) throws -> Data {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.sortedKeys]
        return try encoder.encode(data)
    }

    static func decode(_ bytes: Data) throws -> AppData {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode(AppData.self, from: bytes)
    }
}

/// 自动备份到 iCloud 云盘里的一个文件夹。选一次文件夹就行，免费 Apple ID 也能用。
enum CloudFolder {
    private static let key = "cloudFolder"
    private static let goodKey = "cloudFolderGood"
    private static let badKey = "cloudFolderBad"

    static var isSet: Bool { UserDefaults.standard.data(forKey: key) != nil }
    /// 上次放进去是什么时候
    static var lastGood: Date? { UserDefaults.standard.object(forKey: goodKey) as? Date }
    /// 从什么时候开始放不进去的。好着就是空
    static var badSince: Date? { UserDefaults.standard.object(forKey: badKey) as? Date }

    /// 放不进去超过一天才说，偶尔断一下网不打扰
    static func note(now: Date) -> String? {
        guard isSet, let badSince else { return nil }
        let days = Int(now.timeIntervalSince(badSince) / 86_400)
        return days < 1 ? nil : "单子有 \(days) 天没存到云盘了，让家里人看一下。"
    }

    static func remember(_ folder: URL) -> Bool {
        let opened = folder.startAccessingSecurityScopedResource()
        defer { if opened { folder.stopAccessingSecurityScopedResource() } }
        guard let mark = try? folder.bookmarkData() else { return false }
        forget()
        UserDefaults.standard.set(mark, forKey: key)
        return true
    }

    static func forget() {
        for name in [key, goodKey, badKey] { UserDefaults.standard.removeObject(forKey: name) }
    }

    static func put(_ bytes: Data, name: String) {
        guard let mark = UserDefaults.standard.data(forKey: key) else { return }
        do {
            var isStale = false
            let folder = try URL(resolvingBookmarkData: mark, bookmarkDataIsStale: &isStale)
            let opened = folder.startAccessingSecurityScopedResource()
            defer { if opened { folder.stopAccessingSecurityScopedResource() } }
            try bytes.write(to: folder.appending(path: name), options: .atomic)
            if isStale, let fresh = try? folder.bookmarkData() {
                UserDefaults.standard.set(fresh, forKey: key)
            }
            UserDefaults.standard.set(Date(), forKey: goodKey)
            UserDefaults.standard.removeObject(forKey: badKey)
        } catch {
            if badSince == nil { UserDefaults.standard.set(Date(), forKey: badKey) }
        }
    }
}
