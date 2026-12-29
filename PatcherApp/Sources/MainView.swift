import SwiftUI
import UniformTypeIdentifiers
import UIKit

@MainActor
final class PatcherViewModel: ObservableObject {
    @Published var serverURL: String = UserDefaults.standard.string(forKey: "fg_server_url") ?? "http://192.168.1.159:8890"
    @Published var apiKey: String = UserDefaults.standard.string(forKey: "fg_api_key") ?? "fg_cli_rlST4Ydc2lBae1GtrQ1OmY7lXwcgqkcC"

    @Published var sourceMode: String = "pi" // "pi" | "cloud" | "local"
    @Published var selectedProfile: String = "lite" // "full" | "lite"
    @Published var displayName: String = "Fgram"
    @Published var bundleId: String = ""
    @Published var iconPreset: String = "default"
    @Published var themeStyle: String = "monochromeSystem"

    @Published var cancelSend: Bool = true
    @Published var hideStories: Bool = false
    @Published var showDeleted: Bool = false
    @Published var hideOnline: Bool = false

    @Published var latestRelease: PiLatestRelease?
    @Published var githubRelease: GitHubReleaseInfo?
    @Published var plugins: [PiPluginItem] = []
    @Published var selectedPluginIds: Set<String> = []
    @Published var localIpaURL: URL?

    @Published var statusLine: String = "Подключение к Raspberry Pi..."
    @Published var isBusy: Bool = false
    @Published var progress: Double = 0.0
    @Published var builtIpaURL: URL?
    @Published var errorMessage: String?

    init() {
        Task { await refreshAll() }
    }

    func saveServerConfig() {
        UserDefaults.standard.set(serverURL.trimmingCharacters(in: .whitespacesAndNewlines), forKey: "fg_server_url")
        UserDefaults.standard.set(apiKey.trimmingCharacters(in: .whitespacesAndNewlines), forKey: "fg_api_key")
    }

    func refreshAll() async {
        saveServerConfig()
        statusLine = "Проверка Raspberry Pi и облака..."
        errorMessage = nil

        do {
            let rel = try await PiApiClient.fetchLatestRelease(serverURL: serverURL, apiKey: apiKey)
            latestRelease = rel
            plugins = await PiApiClient.fetchPlugins(serverURL: serverURL, apiKey: apiKey)
            let free = rel.serverDiskFreeMB.map { String(format: "%.0f МБ", $0) } ?? "—"
            statusLine = "Pi онлайн · v\(rel.version) · свободно \(free)"
        } catch {
            latestRelease = nil
            // If home Pi is unreachable (cellular/VPN or local network off), load GitHub cloud release automatically
            if let gh = try? await PiApiClient.fetchGitHubLatestRelease() {
                githubRelease = gh
                plugins = await PiApiClient.fetchPlugins(serverURL: serverURL, apiKey: apiKey)
                if sourceMode == "pi" {
                    sourceMode = "cloud"
                }
                statusLine = "Pi недоступен · Облако \(gh.tag)"
            } else {
                statusLine = "Pi недоступен · проверьте Wi-Fi и Локальную сеть"
                errorMessage = "Нет доступа к \(serverURL) (проверьте Wi-Fi, VPN и Настройки -> Fgram Patcher -> Локальная сеть)."
            }
        }
    }

    func syncPiNow() async {
        isBusy = true
        statusLine = "Синхронизация исходников и релиза..."
        errorMessage = nil
        defer { isBusy = false }
        do {
            let st = try await PiApiClient.syncPiFromGitHub(serverURL: serverURL, apiKey: apiKey)
            statusLine = "Синк Pi завершён: \(st)"
            sourceMode = "pi"
            await refreshAll()
        } catch {
            await refreshAll()
            if githubRelease != nil {
                errorMessage = "Pi офлайн — переключено на сборку из облака GitHub."
            } else {
                errorMessage = error.localizedDescription
            }
        }
    }

    private func buildDefaultsData() -> Data? {
        let obj: [String: Any] = [
            "seedVersion": UUID().uuidString.prefix(8).description,
            "themeStyle": themeStyle,
            "cancelSendDelayEnabled": cancelSend,
            "hideStoriesBar": hideStories,
            "showDeletedMessages": showDeleted,
            "hideOnlineStatus": hideOnline,
            "serverApiKey": apiKey,
            "enabledPluginIds": Array(selectedPluginIds),
        ]
        return try? JSONSerialization.data(withJSONObject: obj, options: [.prettyPrinted])
    }

    private func downloadSelectedPlugins() async -> [(filename: String, data: Data)] {
        var list: [(filename: String, data: Data)] = []
        for pid in selectedPluginIds {
            guard let item = plugins.first(where: { $0.id == pid }),
                  let data = await PiApiClient.fetchPluginSource(file: item.file, serverURL: serverURL, apiKey: apiKey) else {
                continue
            }
            list.append((filename: item.file, data: data))
        }
        return list
    }

    func buildIpa() async {
        saveServerConfig()
        isBusy = true
        progress = 0.04
        errorMessage = nil
        builtIpaURL = nil
        defer { isBusy = false }

        let safeName = displayName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Fgram" : displayName.trimmingCharacters(in: .whitespacesAndNewlines)
        let ver = latestRelease?.version ?? githubRelease?.tag.replacingOccurrences(of: "v", with: "") ?? "13.5"
        let suffix = selectedProfile == "full" ? "Full" : "Lite"
        let docsDir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first ?? FileManager.default.temporaryDirectory
        let outURL = docsDir.appendingPathComponent("\(safeName)-\(ver)-\(suffix).ipa")

        do {
            if sourceMode == "pi" {
                statusLine = "Сборка \(suffix) IPA на Raspberry Pi..."
                let downloaded = try await PiApiClient.buildCustomIpaOnPi(
                    serverURL: serverURL,
                    apiKey: apiKey,
                    variant: selectedProfile,
                    displayName: safeName,
                    bundleId: bundleId.trimmingCharacters(in: .whitespacesAndNewlines),
                    iconPreset: iconPreset,
                    themeStyle: themeStyle,
                    cancelSend: cancelSend,
                    hideStories: hideStories,
                    showDeleted: showDeleted,
                    hideOnline: hideOnline,
                    pluginIds: Array(selectedPluginIds),
                    outputURL: outURL
                ) { pct in
                    self.progress = pct
                    self.statusLine = String(format: "Загрузка IPA: %.0f%%", pct * 100)
                }
                builtIpaURL = downloaded
                progress = 1.0
                let size = (try? FileManager.default.attributesOfItem(atPath: downloaded.path)[.size] as? NSNumber)?.int64Value ?? 0
                statusLine = String(format: "Готово: %@ (%.1f МБ)", downloaded.lastPathComponent, Double(size) / (1024 * 1024))
            } else if sourceMode == "cloud" {
                let gh = try await PiApiClient.fetchGitHubLatestRelease()
                githubRelease = gh
                guard let dlURL = (selectedProfile == "full" ? gh.fullURL : gh.liteURL) ?? gh.fullURL ?? gh.liteURL else {
                    throw NSError(domain: "FgramPatcher", code: 404, userInfo: [NSLocalizedDescriptionKey: "IPA не найден в релизе GitHub"])
                }
                let baseTmp = FileManager.default.temporaryDirectory.appendingPathComponent("base-\(suffix).ipa")
                statusLine = "Скачивание базы из облака..."
                _ = try await PiApiClient.downloadURLToFile(url: dlURL, outputURL: baseTmp) { pct in
                    self.progress = pct * 0.65
                    self.statusLine = String(format: "Загрузка базы: %.0f%%", pct * 100)
                }
                let bundled = await downloadSelectedPlugins()
                let options = LocalIpaPatcher.PatchOptions(
                    profile: selectedProfile,
                    displayName: safeName,
                    bundleId: bundleId.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : bundleId.trimmingCharacters(in: .whitespacesAndNewlines),
                    defaultsJSON: buildDefaultsData(),
                    plugins: bundled
                )
                statusLine = "Патчинг IPA на iPhone..."
                let summary = try await Task.detached(priority: .userInitiated) {
                    try LocalIpaPatcher.patch(sourceURL: baseTmp, outputURL: outURL, options: options) { pct, msg in
                        Task { @MainActor in
                            self.progress = 0.65 + pct * 0.35
                            self.statusLine = msg
                        }
                    }
                }.value
                try? FileManager.default.removeItem(at: baseTmp)
                builtIpaURL = summary.outputURL
                progress = 1.0
                statusLine = String(format: "Готово: %@ (%.1f МБ)", outURL.lastPathComponent, Double(summary.sizeBytes) / (1024 * 1024))
            } else {
                guard let localIpaURL else {
                    errorMessage = "Выберите локальный .ipa файл"
                    return
                }
                statusLine = "Патчинг локального IPA..."
                let granted = localIpaURL.startAccessingSecurityScopedResource()
                defer { if granted { localIpaURL.stopAccessingSecurityScopedResource() } }
                let bundled = await downloadSelectedPlugins()
                let options = LocalIpaPatcher.PatchOptions(
                    profile: selectedProfile,
                    displayName: safeName,
                    bundleId: bundleId.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : bundleId.trimmingCharacters(in: .whitespacesAndNewlines),
                    defaultsJSON: buildDefaultsData(),
                    plugins: bundled
                )
                let summary = try await Task.detached(priority: .userInitiated) {
                    try LocalIpaPatcher.patch(sourceURL: localIpaURL, outputURL: outURL, options: options) { pct, msg in
                        Task { @MainActor in
                            self.progress = pct
                            self.statusLine = msg
                        }
                    }
                }.value
                builtIpaURL = summary.outputURL
                statusLine = String(format: "Готово: %@ (%.1f МБ)", outURL.lastPathComponent, Double(summary.sizeBytes) / (1024 * 1024))
            }
        } catch {
            errorMessage = error.localizedDescription
            statusLine = "Ошибка сборки"
            progress = 0.0
        }
    }

    func openInSideloader(scheme: String) {
        let ipaDirect = PiApiClient.customInstallURL(
            serverURL: serverURL,
            apiKey: apiKey,
            variant: selectedProfile,
            displayName: displayName.isEmpty ? "Fgram" : displayName,
            bundleId: bundleId.trimmingCharacters(in: .whitespacesAndNewlines),
            iconPreset: iconPreset,
            themeStyle: themeStyle,
            cancelSend: cancelSend,
            hideStories: hideStories,
            showDeleted: showDeleted,
            hideOnline: hideOnline,
            pluginIds: Array(selectedPluginIds)
        )
        guard let encoded = ipaDirect.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let url = URL(string: "\(scheme)://install?url=\(encoded)") else { return }
        UIApplication.shared.open(url)
    }
}

struct MainView: View {
    @StateObject private var vm = PatcherViewModel()
    @State private var showFileImporter = false
    @State private var showShareSheet = false
    @State private var showServerConfig = false

    private let greyBg = Color(red: 150/255, green: 150/255, blue: 150/255)
    private let cardBg = Color(red: 120/255, green: 120/255, blue: 122/255)
    private let cardHighlight = Color(red: 100/255, green: 100/255, blue: 103/255)

    var body: some View {
        ZStack {
            greyBg.ignoresSafeArea()
            ScrollView(showsIndicators: false) {
                VStack(spacing: 14) {
                    headerBar
                    profileBento
                    customizationCard
                    if !vm.plugins.isEmpty {
                        pluginsCard
                    }
                    buildActionCard
                    if showServerConfig {
                        serverCard
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .padding(.bottom, 34)
            }
        }
        .fileImporter(
            isPresented: $showFileImporter,
            allowedContentTypes: [UTType(filenameExtension: "ipa") ?? .data]
        ) { result in
            if case let .success(url) = result {
                vm.localIpaURL = url
                vm.statusLine = "Выбран файл: \(url.lastPathComponent)"
            }
        }
        .sheet(isPresented: $showShareSheet) {
            if let url = vm.builtIpaURL {
                ActivitySheet(items: [url])
            }
        }
    }

    private var headerBar: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("Fgram Patcher")
                    .font(.system(size: 24, weight: .bold))
                    .foregroundColor(.white)
                Text(vm.statusLine)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundColor(.white.opacity(0.88))
                    .lineLimit(2)
            }
            Spacer()
            Button {
                Task { await vm.syncPiNow() }
            } label: {
                Image(systemName: "arrow.triangle.2.circlepath")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(.black)
                    .frame(width: 36, height: 36)
                    .background(Color.white)
                    .clipShape(Circle())
            }
            Button {
                withAnimation(.easeInOut(duration: 0.2)) { showServerConfig.toggle() }
            } label: {
                Image(systemName: "server.rack")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(.white)
                    .frame(width: 36, height: 36)
                    .background(cardBg)
                    .clipShape(Circle())
            }
        }
    }

    private var profileBento: some View {
        let fullSz = vm.latestRelease?.variants?["full"]?.sizeBytes ?? vm.githubRelease?.fullSize
        let liteSz = vm.latestRelease?.variants?["lite"]?.sizeBytes ?? vm.githubRelease?.liteSize
        return VStack(alignment: .leading, spacing: 8) {
            Text("Профиль сборки IPA")
                .font(.system(size: 14, weight: .bold))
                .foregroundColor(.white)
            HStack(spacing: 10) {
                profileTile(
                    id: "full",
                    title: "Full (с виджетами)",
                    sub: "ESign · Feather · GBox · Scarlet",
                    size: fullSz
                )
                profileTile(
                    id: "lite",
                    title: "Lite (без виджетов)",
                    sub: "AltStore · SideStore · Sideloadly",
                    size: liteSz
                )
            }
        }
    }

    private func profileTile(id: String, title: String, sub: String, size: Int64?) -> some View {
        let active = vm.selectedProfile == id
        let sizeText = (size ?? 0) > 0 ? String(format: "%.1f МБ", Double(size ?? 0) / (1024 * 1024)) : "—"
        return Button {
            vm.selectedProfile = id
        } label: {
            VStack(alignment: .leading, spacing: 6) {
                Text(title)
                    .font(.system(size: 15, weight: .bold))
                    .foregroundColor(.white)
                    .multilineTextAlignment(.leading)
                Text(sub)
                    .font(.system(size: 12))
                    .foregroundColor(.white.opacity(0.82))
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 4)
                Text(sizeText)
                    .font(.system(size: 12, weight: .bold))
                    .foregroundColor(active ? .white : .white.opacity(0.75))
            }
            .padding(14)
            .frame(maxWidth: .infinity, minHeight: 112, alignment: .topLeading)
            .background(active ? cardHighlight : cardBg)
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .stroke(active ? Color.white : Color.white.opacity(0.22), lineWidth: active ? 2 : 1)
            )
        }
        .buttonStyle(.plain)
    }

    private var customizationCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Picker("Источник", selection: $vm.sourceMode) {
                Text("Pi Сервер").tag("pi")
                Text("GitHub").tag("cloud")
                Text("Файл IPA").tag("local")
            }
            .pickerStyle(.segmented)

            if vm.sourceMode == "local" {
                Button {
                    showFileImporter = true
                } label: {
                    HStack {
                        Image(systemName: "doc.badge.plus")
                        Text(vm.localIpaURL?.lastPathComponent ?? "Выбрать .ipa из Файлов")
                        Spacer()
                    }
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundColor(.black)
                    .padding(12)
                    .background(Color.white)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
            }

            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Название").font(.system(size: 12, weight: .semibold)).foregroundColor(.white.opacity(0.85))
                    TextField("Fgram", text: $vm.displayName)
                        .textFieldStyle(.plain)
                        .padding(10)
                        .background(cardHighlight)
                        .cornerRadius(12)
                        .foregroundColor(.white)
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text("Bundle ID").font(.system(size: 12, weight: .semibold)).foregroundColor(.white.opacity(0.85))
                    TextField("Оригинал", text: $vm.bundleId)
                        .textFieldStyle(.plain)
                        .autocapitalization(.none)
                        .padding(10)
                        .background(cardHighlight)
                        .cornerRadius(12)
                        .foregroundColor(.white)
                }
            }

            HStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Тема").font(.system(size: 12, weight: .semibold)).foregroundColor(.white.opacity(0.85))
                    Picker("", selection: $vm.themeStyle) {
                        Text("Серый").tag("monochromeSystem")
                        Text("Светлая").tag("monochromeLight")
                        Text("AMOLED").tag("monochromeAmoled")
                    }
                    .tint(.white)
                    .frame(maxWidth: .infinity)
                    .padding(4)
                    .background(cardHighlight)
                    .cornerRadius(12)
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text("Иконка").font(.system(size: 12, weight: .semibold)).foregroundColor(.white.opacity(0.85))
                    Picker("", selection: $vm.iconPreset) {
                        Text("Black").tag("default")
                        Text("White").tag("white")
                        Text("Chrome").tag("chrome")
                        Text("Obsidian").tag("obsidian")
                        Text("Ice").tag("ice")
                    }
                    .tint(.white)
                    .frame(maxWidth: .infinity)
                    .padding(4)
                    .background(cardHighlight)
                    .cornerRadius(12)
                }
            }

            Toggle("Отмена отправки (крестик)", isOn: $vm.cancelSend).tint(.white).foregroundColor(.white)
            Toggle("Скрыть шторку сторисов", isOn: $vm.hideStories).tint(.white).foregroundColor(.white)
            Toggle("Показывать удалённые", isOn: $vm.showDeleted).tint(.white).foregroundColor(.white)
            Toggle("Скрывать свой онлайн", isOn: $vm.hideOnline).tint(.white).foregroundColor(.white)
        }
        .padding(16)
        .background(cardBg)
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(Color.white.opacity(0.22), lineWidth: 1))
    }

    private var pluginsCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Вшить JS-плагины")
                .font(.system(size: 14, weight: .bold))
                .foregroundColor(.white)
            ForEach(vm.plugins) { plugin in
                let isOn = vm.selectedPluginIds.contains(plugin.id)
                Toggle(isOn: Binding(
                    get: { isOn },
                    set: { newVal in
                        if newVal { vm.selectedPluginIds.insert(plugin.id) }
                        else { vm.selectedPluginIds.remove(plugin.id) }
                    }
                )) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(plugin.name).font(.system(size: 15, weight: .semibold)).foregroundColor(.white)
                        if let desc = plugin.description {
                            Text(desc).font(.system(size: 12)).foregroundColor(.white.opacity(0.8))
                        }
                    }
                }
                .tint(.white)
            }
        }
        .padding(16)
        .background(cardBg)
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(Color.white.opacity(0.22), lineWidth: 1))
    }

    private var buildActionCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            if vm.isBusy || vm.progress > 0 {
                ProgressView(value: vm.progress)
                    .tint(.white)
            }
            if let err = vm.errorMessage {
                Text(err)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundColor(.black)
                    .padding(10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.white.opacity(0.85))
                    .cornerRadius(12)
            }
            Button {
                Task { await vm.buildIpa() }
            } label: {
                Text(vm.isBusy ? "Сборка IPA..." : "Собрать IPA")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundColor(.black)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .background(Color.white)
                    .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
            }
            .disabled(vm.isBusy)

            if vm.builtIpaURL != nil {
                Button {
                    showShareSheet = true
                } label: {
                    HStack {
                        Image(systemName: "square.and.arrow.up")
                        Text("Открыть / Установить (GBox, ESign, Feather, Файлы)")
                    }
                    .font(.system(size: 14, weight: .bold))
                    .foregroundColor(.white)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(cardHighlight)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
            }
            if vm.sourceMode == "pi" && vm.latestRelease != nil {
                HStack(spacing: 8) {
                    Button {
                        vm.openInSideloader(scheme: "altstore")
                    } label: {
                        Text("AltStore")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .background(cardHighlight)
                            .cornerRadius(12)
                    }
                    Button {
                        vm.openInSideloader(scheme: "sidestore")
                    } label: {
                        Text("SideStore")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundColor(.white)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .background(cardHighlight)
                            .cornerRadius(12)
                    }
                }
            }
        }
        .padding(16)
        .background(cardBg)
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(Color.white.opacity(0.22), lineWidth: 1))
    }

    private var serverCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Подключение к Raspberry Pi")
                .font(.system(size: 14, weight: .bold))
                .foregroundColor(.white)
            TextField("URL сервера", text: $vm.serverURL)
                .textFieldStyle(.plain)
                .autocapitalization(.none)
                .padding(10)
                .background(cardHighlight)
                .cornerRadius(12)
                .foregroundColor(.white)
            SecureField("API ключ", text: $vm.apiKey)
                .textFieldStyle(.plain)
                .padding(10)
                .background(cardHighlight)
                .cornerRadius(12)
                .foregroundColor(.white)
            Button {
                Task { await vm.refreshAll() }
            } label: {
                Text("Сохранить и проверить")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundColor(.black)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 10)
                    .background(Color.white)
                    .cornerRadius(12)
            }
        }
        .padding(16)
        .background(cardBg)
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(Color.white.opacity(0.22), lineWidth: 1))
    }
}

private struct ActivitySheet: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }
    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
