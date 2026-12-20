import AppKit
import Combine
import SwiftUI

@main
struct TikTokCounterApp: App {
    @StateObject private var model = DashboardModel()

    var body: some Scene {
        Window("TIKTOK CONTADOR", id: "dashboard") {
            CounterDashboard(model: model)
                .frame(minWidth: 760, minHeight: 660)
        }
        .defaultSize(width: 860, height: 740)
        .windowResizability(.contentMinSize)
    }
}

struct SavedVideo: Codable, Identifiable, Sendable {
    let id: String
    let handle: String
    var follows: Bool

    var url: URL {
        var components = URLComponents()
        components.scheme = "https"
        components.host = "www.tiktok.com"
        components.path = "/@\(handle)/video/\(id)"
        return components.url!
    }

    var label: String { "@\(handle) · …\(id.suffix(7))" }

    static func from(_ text: String) -> SavedVideo? {
        guard let url = URL(string: text.trimmingCharacters(in: .whitespacesAndNewlines)),
              url.scheme?.lowercased() == "https",
              let host = url.host?.lowercased(),
              ["tiktok.com", "www.tiktok.com", "m.tiktok.com"].contains(host),
              url.user == nil, url.password == nil, url.port == nil else { return nil }
        let parts = url.path.split(separator: "/")
        guard parts.count == 3, parts[0].hasPrefix("@"), parts[1] == "video" else { return nil }
        let handle = String(parts[0].dropFirst())
        let id = String(parts[2])
        guard handle.range(of: #"^[A-Za-z0-9_.]{1,24}$"#, options: .regularExpression) != nil,
              id.range(of: #"^[0-9]{1,20}$"#, options: .regularExpression) != nil else { return nil }
        return SavedVideo(id: id, handle: handle, follows: true)
    }
}

struct Counts: Codable, Sendable {
    let playCount: Int
    let diggCount: Int
    let commentCount: Int
    let shareCount: Int

    enum CodingKeys: String, CodingKey {
        case playCount = "play_count"
        case diggCount = "digg_count"
        case commentCount = "comment_count"
        case shareCount = "share_count"
    }

    var isValid: Bool { [playCount, diggCount, commentCount, shareCount].allSatisfy { $0 >= 0 } }
}

struct VideoSnapshot: Codable, Sendable {
    var counts: Counts?
    var lastSuccess: Date?
    var lastAttempt: Date
    var error: String?
}

private struct VideoResponse: Decodable {
    let id: String
    let counts: Counts

    enum CodingKeys: String, CodingKey { case id }

    init(from decoder: Decoder) throws {
        id = try decoder.container(keyedBy: CodingKeys.self).decode(String.self, forKey: .id)
        counts = try Counts(from: decoder)
    }
}

private enum QueryResult: Sendable {
    case success(Counts)
    case failure(String)

    static func fetch(_ video: SavedVideo) -> Self {
        let cli = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/TikTok Contador/tt")
        guard FileManager.default.isExecutableFile(atPath: cli.path) else {
            return .failure("Falta instalar tt. Consulta las instrucciones del README.")
        }
        let process = Process()
        process.executableURL = cli
        process.arguments = ["video", video.url.absoluteString, "--quiet", "--output", "json", "--no-cache", "--timeout", "20s", "--retries", "0"]
        let stdout = Pipe()
        process.standardOutput = stdout
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
        } catch {
            return .failure("No se pudo abrir la herramienta de consulta de TikTok.")
        }
        let data = stdout.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()

        switch process.terminationStatus {
        case 0:
            guard let videos = try? JSONDecoder().decode([VideoResponse].self, from: data),
                  let response = videos.first(where: { $0.id == video.id }),
                  response.counts.isValid else {
                return .failure("TikTok no devolvió contadores válidos para este vídeo.")
            }
            return .success(response.counts)
        case 3, 6:
            return .failure("El vídeo no está disponible. Comprueba que siga publicado y sea público.")
        case 4:
            return .failure("TikTok bloqueó la consulta. Puedes volver a intentarlo más tarde.")
        default:
            return .failure("No se pudo actualizar el vídeo. Inténtalo de nuevo más tarde.")
        }
    }
}


struct SavedProfile: Codable, Identifiable, Sendable {
    let handle: String
    var follows: Bool
    var id: String { handle.lowercased() }
    var label: String { "@\(handle)" }

    static func from(_ input: String) -> SavedProfile? {
        let value = input.trimmingCharacters(in: .whitespacesAndNewlines)
        let candidate: String
        if value.hasPrefix("@") {
            candidate = String(value.dropFirst())
        } else if let url = URL(string: value),
                  let host = url.host?.lowercased(),
                  ["tiktok.com", "www.tiktok.com", "m.tiktok.com"].contains(host) {
            let first = url.path.split(separator: "/").first.map(String.init) ?? ""
            guard first.hasPrefix("@") else { return nil }
            candidate = String(first.dropFirst())
        } else {
            candidate = value
        }
        guard candidate.range(of: #"^[A-Za-z0-9_.]{1,24}$"#, options: .regularExpression) != nil else { return nil }
        return SavedProfile(handle: candidate, follows: true)
    }
}

struct ProfileStats: Codable, Sendable {
    let followerCount: Int
    let followingCount: Int
    let heartCount: Int
    let videoCount: Int
    let nickname: String
    let verified: Bool

    enum CodingKeys: String, CodingKey {
        case followerCount = "follower_count"
        case followingCount = "following_count"
        case heartCount = "heart_count"
        case videoCount = "video_count"
        case nickname, verified
    }

    var isValid: Bool {
        followerCount >= 0 && followingCount >= 0 && heartCount >= 0 && videoCount >= 0
    }
}

private struct ProfileResponse: Decodable {
    let uniqueID: String
    let stats: ProfileStats

    enum CodingKeys: String, CodingKey { case uniqueID = "unique_id" }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        uniqueID = try container.decode(String.self, forKey: .uniqueID)
        stats = try ProfileStats(from: decoder)
    }
}

struct ProfileHistoryPoint: Codable, Identifiable, Sendable {
    let id: UUID
    let date: Date
    let followers: Int

    init(date: Date, followers: Int) {
        id = UUID()
        self.date = date
        self.followers = followers
    }
}

struct ProfileSnapshot: Codable, Sendable {
    var stats: ProfileStats?
    var lastSuccess: Date?
    var lastAttempt: Date
    var error: String?
    var history: [ProfileHistoryPoint] = []
}

private enum ProfileQueryResult: Sendable {
    case success(ProfileStats)
    case failure(String)

    static func fetch(_ profile: SavedProfile) -> Self {
        let cli = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/TikTok Contador/tt")
        guard FileManager.default.isExecutableFile(atPath: cli.path) else {
            return .failure("Falta instalar tt. Consulta el README.")
        }
        let process = Process()
        process.executableURL = cli
        process.arguments = ["user", profile.handle, "--output", "json", "--quiet", "--no-cache", "--timeout", "20s", "--retries", "0"]
        let stdout = Pipe()
        process.standardOutput = stdout
        process.standardError = FileHandle.nullDevice
        do {
            try process.run()
        } catch {
            return .failure("No se pudo iniciar la consulta del perfil.")
        }
        let data = stdout.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            return .failure("No se pudo consultar el perfil. Comprueba que sea público.")
        }
        guard let rows = try? JSONDecoder().decode([ProfileResponse].self, from: data),
              let row = rows.first, row.stats.isValid else {
            return .failure("TikTok no devolvió estadísticas válidas.")
        }
        return .success(row.stats)
    }
}

@MainActor
final class DashboardModel: ObservableObject {
    @Published private(set) var videos: [SavedVideo]
    @Published private(set) var selectedID: String
    @Published private(set) var intervalMinutes: Int
    @Published private(set) var isMonitoring = false
    @Published private(set) var activeQueries: Set<String> = []
    @Published private(set) var snapshots: [String: VideoSnapshot]
    @Published private(set) var selectedMode = "videos"
    @Published private(set) var profiles: [SavedProfile] = []
    @Published private(set) var selectedProfileID = ""
    @Published private(set) var profileSnapshots: [String: ProfileSnapshot] = [:]
    @Published private(set) var activeProfileQueries: Set<String> = []
    @Published var profileInput = ""
    @Published private(set) var profileInputError: String?
    @Published var link = ""
    @Published private(set) var linkError: String?
    private var monitorTask: Task<Void, Never>?
    private let defaults = UserDefaults.standard

    init() {
        let storedVideos = defaults.data(forKey: "savedTikTokVideos")
            .flatMap { try? JSONDecoder().decode([SavedVideo].self, from: $0) }
        let loadedVideos = storedVideos ?? []
        videos = loadedVideos
        let lastSelection = defaults.string(forKey: "selectedTikTokVideo")
        selectedID = loadedVideos.first(where: { $0.id == lastSelection })?.id ?? loadedVideos.first?.id ?? ""
        let storedInterval = defaults.integer(forKey: "monitorIntervalMinutes")
        intervalMinutes = [15, 30, 60].contains(storedInterval) ? storedInterval : 60
        let storedMode = defaults.string(forKey: "tiktokCounterMode")
        selectedMode = ["videos", "profiles"].contains(storedMode ?? "") ? storedMode! : "videos"
        snapshots = defaults.data(forKey: "tiktokVideoSnapshots")
            .flatMap { try? JSONDecoder().decode([String: VideoSnapshot].self, from: $0) } ?? [:]
        profiles = defaults.data(forKey: "savedTikTokProfiles")
            .flatMap { try? JSONDecoder().decode([SavedProfile].self, from: $0) } ?? []
        let savedProfile = defaults.string(forKey: "selectedTikTokProfile")
        selectedProfileID = profiles.first(where: { $0.id == savedProfile })?.id ?? profiles.first?.id ?? ""
        profileSnapshots = defaults.data(forKey: "tiktokProfileSnapshots")
            .flatMap { try? JSONDecoder().decode([String: ProfileSnapshot].self, from: $0) } ?? [:]
    }

    var selectedProfile: SavedProfile? { profiles.first { $0.id == selectedProfileID } }
    var selectedProfileSnapshot: ProfileSnapshot? { profileSnapshots[selectedProfileID] }
    var followedProfileCount: Int { profiles.filter(\.follows).count }

    func selectMode(_ mode: String) {
        selectedMode = mode
        defaults.set(mode, forKey: "tiktokCounterMode")
    }

    func selectProfile(_ id: String) {
        selectedProfileID = id
        defaults.set(id, forKey: "selectedTikTokProfile")
    }

    func addProfile() {
        guard let profile = SavedProfile.from(profileInput) else {
            profileInputError = "Escribe un usuario o pega el enlace de un perfil público."
            return
        }
        profileInput = ""
        profileInputError = nil
        if !profiles.contains(where: { $0.id == profile.id }) {
            profiles.append(profile)
            saveProfiles()
        }
        selectProfile(profile.id)
        Task { await checkProfile(profile) }
    }

    func removeSelectedProfile() {
        guard let index = profiles.firstIndex(where: { $0.id == selectedProfileID }) else { return }
        let removed = profiles.remove(at: index)
        profileSnapshots.removeValue(forKey: removed.id)
        defaults.set(try? JSONEncoder().encode(profileSnapshots), forKey: "tiktokProfileSnapshots")
        selectProfile(profiles.isEmpty ? "" : profiles[min(index, profiles.count - 1)].id)
        saveProfiles()
        if followedProfileCount == 0 { stopMonitoring() }
    }

    func setProfileFollowed(_ follows: Bool, for id: String) {
        guard let index = profiles.firstIndex(where: { $0.id == id }) else { return }
        profiles[index].follows = follows
        saveProfiles()
        if followedProfileCount == 0 { stopMonitoring() }
        if follows && isMonitoring {
            let profile = profiles[index]
            Task { await checkProfile(profile) }
        }
    }

    func checkProfile(_ profile: SavedProfile) async {
        guard activeProfileQueries.insert(profile.id).inserted else { return }
        defer { activeProfileQueries.remove(profile.id) }
        let result = await Task.detached(priority: .utility) {
            ProfileQueryResult.fetch(profile)
        }.value
        let now = Date()
        switch result {
        case .success(let stats):
            var snapshot = profileSnapshots[profile.id] ??
                ProfileSnapshot(stats: nil, lastSuccess: nil, lastAttempt: now, error: nil)
            if snapshot.history.last?.followers != stats.followerCount {
                snapshot.history.append(ProfileHistoryPoint(date: now, followers: stats.followerCount))
                if snapshot.history.count > 500 {
                    snapshot.history.removeFirst(snapshot.history.count - 500)
                }
            }
            snapshot.stats = stats
            snapshot.lastSuccess = now
            snapshot.lastAttempt = now
            snapshot.error = nil
            profileSnapshots[profile.id] = snapshot
        case .failure(let message):
            var snapshot = profileSnapshots[profile.id] ??
                ProfileSnapshot(stats: nil, lastSuccess: nil, lastAttempt: now, error: nil)
            snapshot.lastAttempt = now
            snapshot.error = message
            profileSnapshots[profile.id] = snapshot
        }
        defaults.set(try? JSONEncoder().encode(profileSnapshots), forKey: "tiktokProfileSnapshots")
    }

    private func checkFollowedProfiles() async {
        for profile in profiles.filter(\.follows) {
            guard !Task.isCancelled else { return }
            if profiles.contains(where: { $0.id == profile.id && $0.follows }) {
                await checkProfile(profile)
            }
        }
    }

    private func saveProfiles() {
        defaults.set(try? JSONEncoder().encode(profiles), forKey: "savedTikTokProfiles")
    }

    var selectedVideo: SavedVideo? { videos.first { $0.id == selectedID } }
    var selectedSnapshot: VideoSnapshot? { snapshots[selectedID] }
    var followedCount: Int { videos.filter(\.follows).count }

    func select(_ id: String) {
        selectedID = id
        defaults.set(id, forKey: "selectedTikTokVideo")
    }

    func addLink() {
        guard let video = SavedVideo.from(link) else {
            linkError = "Pega el enlace completo del vídeo de TikTok."
            return
        }
        link = ""
        linkError = nil
        if !videos.contains(where: { $0.id == video.id }) {
            videos.append(video)
            saveVideos()
        }
        select(video.id)
    }

    func removeSelected() {
        guard let index = videos.firstIndex(where: { $0.id == selectedID }) else { return }
        videos.remove(at: index)
        select(videos.isEmpty ? "" : videos[min(index, videos.count - 1)].id)
        saveVideos()
        if followedCount == 0 { stopMonitoring() }
    }

    func setFollowed(_ follows: Bool, for id: String) {
        guard let index = videos.firstIndex(where: { $0.id == id }) else { return }
        videos[index].follows = follows
        saveVideos()
        if followedCount == 0 { stopMonitoring() }
        if follows, isMonitoring {
            let video = videos[index]
            Task { await check(video) }
        }
    }

    func setInterval(_ minutes: Int) {
        intervalMinutes = minutes
        defaults.set(minutes, forKey: "monitorIntervalMinutes")
        if isMonitoring { startMonitoring(immediately: false) }
    }

    func startMonitoring(immediately: Bool = true) {
        let hasTargets = selectedMode == "profiles" ? followedProfileCount > 0 : followedCount > 0
        guard hasTargets else { return }
        monitorTask?.cancel()
        isMonitoring = true
        monitorTask = Task {
            if immediately { await checkCurrentMode() }
            while !Task.isCancelled {
                do {
                    try await Task.sleep(for: .seconds(intervalMinutes * 60))
                } catch {
                    return
                }
                guard !Task.isCancelled else { return }
                await checkCurrentMode()
            }
        }
    }

    private func checkCurrentMode() async {
        if selectedMode == "profiles" { await checkFollowedProfiles() }
        else { await checkFollowedVideos() }
    }

    func stopMonitoring() {
        monitorTask?.cancel()
        monitorTask = nil
        isMonitoring = false
    }

    func check(_ video: SavedVideo) async {
        guard activeQueries.insert(video.id).inserted else { return }
        defer { activeQueries.remove(video.id) }
        let result = await Task.detached(priority: .utility) {
            QueryResult.fetch(video)
        }.value

        let now = Date()
        switch result {
        case .success(let counts):
            snapshots[video.id] = VideoSnapshot(counts: counts, lastSuccess: now, lastAttempt: now)
        case .failure(let message):
            var snapshot = snapshots[video.id] ?? VideoSnapshot(lastAttempt: now)
            snapshot.lastAttempt = now
            snapshot.error = message
            snapshots[video.id] = snapshot
        }
        defaults.set(try? JSONEncoder().encode(snapshots), forKey: "tiktokVideoSnapshots")
    }

    private func checkFollowedVideos() async {
        let targets = videos.filter(\.follows)
        for video in targets {
            guard !Task.isCancelled else { return }
            if videos.contains(where: { $0.id == video.id && $0.follows }) {
                await check(video)
            }
        }
    }

    private func saveVideos() {
        defaults.set(try? JSONEncoder().encode(videos), forKey: "savedTikTokVideos")
    }
}

struct CounterDashboard: View {
    @ObservedObject var model: DashboardModel

    private let columns = [GridItem(.flexible()), GridItem(.flexible())]
    private let red = Color(red: 1.0, green: 0.13, blue: 0.25)
    private let background = Color(red: 0.055, green: 0.063, blue: 0.078)
    private let metalGradient = LinearGradient(
        colors: [Color(red: 0.91, green: 0.94, blue: 0.98), Color(red: 0.57, green: 0.63, blue: 0.72), Color(red: 0.96, green: 0.97, blue: 1.0)],
        startPoint: .topLeading, endPoint: .bottomTrailing
    )
    private let panelGradient = LinearGradient(
        stops: [
            .init(color: Color(red: 0.27, green: 0.30, blue: 0.35), location: 0),
            .init(color: Color(red: 0.13, green: 0.15, blue: 0.19), location: 0.18),
            .init(color: Color(red: 0.22, green: 0.24, blue: 0.28), location: 0.52),
            .init(color: Color(red: 0.10, green: 0.12, blue: 0.16), location: 1)
        ], startPoint: .topLeading, endPoint: .bottomTrailing
    )
    private let numberFormat = NumberFormatter()

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                header
                Picker("Modalidad", selection: Binding(
                    get: { model.selectedMode },
                    set: { model.selectMode($0) }
                )) {
                    Text("Seguir vídeos").tag("videos")
                    Text("Seguir perfiles").tag("profiles")
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 360)

                if model.selectedMode == "profiles" {
                    profileDashboard
                } else {
                    videoSelector
                    if let video = model.selectedVideo {
                        let counts = model.selectedSnapshot?.counts
                        LazyVGrid(columns: columns, spacing: 14) {
                            metric("Reproducciones", value: counts?.playCount, symbol: "play.fill")
                            metric("Me gusta", value: counts?.diggCount, symbol: "heart.fill")
                            metric("Comentarios", value: counts?.commentCount, symbol: "text.bubble.fill")
                            metric("Compartidos", value: counts?.shareCount, symbol: "arrowshape.turn.up.right.fill")
                        }
                        statusBlock(for: video)
                        controls(for: video)
                    }
                }
            }
            .padding(.horizontal, 28)
            .padding(.top, 22)
            .padding(.bottom, 28)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background {
            ZStack {
                background.ignoresSafeArea()
                RadialGradient(colors: [Color.white.opacity(0.075), .clear], center: .topLeading, startRadius: 10, endRadius: 700)
                    .ignoresSafeArea()
                LinearGradient(colors: [Color.white.opacity(0.025), .clear, Color.black.opacity(0.22)], startPoint: .top, endPoint: .bottom)
                    .ignoresSafeArea()
            }
        }
        .preferredColorScheme(.dark)
        .task(id: model.selectedID) {
            if model.selectedMode == "videos",
               let video = model.selectedVideo,
               model.selectedSnapshot == nil {
                await model.check(video)
            }
        }
        .onAppear {
            numberFormat.numberStyle = .decimal
            numberFormat.locale = Locale(identifier: "es_ES")
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("TIKTOK CONTADOR")
                .font(.system(size: 11, weight: .semibold, design: .rounded))
                .tracking(2.4)
                .foregroundStyle(red)
            Text(model.selectedMode == "profiles"
                 ? (model.selectedProfile.map { "@\($0.handle)" } ?? "Mis perfiles")
                 : (model.selectedVideo.map { "@\($0.handle)" } ?? "Mis vídeos"))
                .font(.system(size: 29, weight: .bold, design: .rounded))
                .foregroundStyle(metalGradient)
        }
    }


    private var profileDashboard: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 10) {
                if let profile = model.selectedProfile {
                    HStack {
                        Picker("Perfil", selection: Binding(
                            get: { model.selectedProfileID },
                            set: model.selectProfile
                        )) {
                            ForEach(model.profiles) { item in
                                Text(item.label).tag(item.id)
                            }
                        }
                        .frame(maxWidth: 300)
                        Toggle("Seguir este perfil", isOn: Binding(
                            get: { profile.follows },
                            set: { model.setProfileFollowed($0, for: profile.id) }
                        ))
                        .toggleStyle(.checkbox)
                        Spacer()
                        Button("Quitar perfil", role: .destructive, action: model.removeSelectedProfile)
                            .buttonStyle(.bordered)
                    }
                }
                HStack(spacing: 10) {
                    TextField("Usuario o enlace del perfil de TikTok", text: $model.profileInput)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit(model.addProfile)
                    Button("Añadir perfil", action: model.addProfile)
                        .buttonStyle(.bordered)
                        .disabled(model.profileInput.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                if let error = model.profileInputError {
                    Label(error, systemImage: "exclamationmark.circle")
                        .font(.system(size: 12))
                        .foregroundStyle(.orange)
                }
            }
            .padding(14)
            .background(panelGradient.opacity(0.72), in: RoundedRectangle(cornerRadius: 13))
            .overlay(RoundedRectangle(cornerRadius: 13).stroke(metalGradient.opacity(0.27), lineWidth: 1))

            if let profile = model.selectedProfile {
                let snapshot = model.selectedProfileSnapshot
                let stats = snapshot?.stats
                Text(stats?.nickname.isEmpty == false ? stats!.nickname : "@\(profile.handle)")
                    .font(.system(size: 21, weight: .semibold, design: .rounded))
                    .foregroundStyle(metalGradient)
                LazyVGrid(columns: columns, spacing: 14) {
                    metric("Seguidores", value: stats?.followerCount, symbol: "person.2.fill")
                    metric("Siguiendo", value: stats?.followingCount, symbol: "person.fill")
                    metric("Me gusta", value: stats?.heartCount, symbol: "heart.fill")
                    metric("Vídeos", value: stats?.videoCount, symbol: "play.rectangle.fill")
                }
                VStack(alignment: .leading, spacing: 7) {
                    if model.activeProfileQueries.contains(profile.id) {
                        Label("Consultando perfil…", systemImage: "arrow.clockwise")
                            .foregroundStyle(.white.opacity(0.78))
                    } else if let error = snapshot?.error {
                        Label(error, systemImage: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                    } else if stats != nil {
                        Label("Lectura disponible", systemImage: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                    }
                    Text(lastUpdatedText(snapshot?.lastSuccess))
                        .foregroundStyle(.white.opacity(0.65))
                    if let points = snapshot?.history, points.count >= 2,
                       let previous = points.dropLast().last, let current = points.last {
                        let delta = current.followers - previous.followers
                        Text("Cambio desde la lectura anterior: \(delta > 0 ? "+" : "")\(delta) seguidores")
                            .foregroundStyle(delta >= 0 ? .green : .orange)
                    }
                    Text("Historial: \(snapshot?.history.count ?? 0) lecturas")
                        .foregroundStyle(.white.opacity(0.65))
                }
                .font(.system(size: 12))
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(panelGradient.opacity(0.72), in: RoundedRectangle(cornerRadius: 13))
                .overlay(RoundedRectangle(cornerRadius: 13).stroke(metalGradient.opacity(0.27), lineWidth: 1))

                HStack(spacing: 10) {
                    Text("Consultar cada")
                        .font(.system(size: 12))
                        .foregroundStyle(.white.opacity(0.66))
                    Picker("Frecuencia", selection: Binding(
                        get: { model.intervalMinutes },
                        set: { model.setInterval($0) }
                    )) {
                        Text("15 minutos").tag(15)
                        Text("30 minutos").tag(30)
                        Text("60 minutos").tag(60)
                    }
                    .labelsHidden()
                    .frame(width: 140)
                    Button {
                        if model.isMonitoring { model.stopMonitoring() }
                        else { model.startMonitoring() }
                    } label: {
                        Label(model.isMonitoring ? "Pausar" : "Iniciar seguimiento",
                              systemImage: model.isMonitoring ? "pause.fill" : "play.fill")
                    }
                    .buttonStyle(.bordered)
                    .tint(red)
                    .disabled(model.followedProfileCount == 0)
                    Button {
                        Task { await model.checkProfile(profile) }
                    } label: {
                        Label(model.activeProfileQueries.contains(profile.id) ? "Consultando…" : "Consultar ahora",
                              systemImage: "arrow.clockwise")
                    }
                    .buttonStyle(.bordered)
                    .disabled(model.activeProfileQueries.contains(profile.id))
                    Spacer(minLength: 4)
                    Button {
                        if let url = URL(string: "https://www.tiktok.com/@\(profile.handle)") {
                            NSWorkspace.shared.open(url)
                        }
                    } label: {
                        Label("Abrir perfil", systemImage: "arrow.up.right.square")
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(red)
                }
                .padding(14)
                .background(panelGradient.opacity(0.68), in: RoundedRectangle(cornerRadius: 13))
                .overlay(RoundedRectangle(cornerRadius: 13).stroke(metalGradient.opacity(0.24), lineWidth: 1))
            } else {
                Text("Añade un perfil público de TikTok para seguir sus estadísticas.")
                    .font(.system(size: 13))
                    .foregroundStyle(.white.opacity(0.65))
                    .padding(18)
            }
        }
        .task(id: model.selectedProfileID) {
            if let profile = model.selectedProfile, model.selectedProfileSnapshot == nil {
                await model.checkProfile(profile)
            }
        }
    }

    private var videoSelector: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let video = model.selectedVideo {
                HStack(spacing: 12) {
                    Picker("Vídeo", selection: Binding(get: { model.selectedID }, set: model.select)) {
                        ForEach(model.videos) { saved in
                            Text(saved.label).tag(saved.id)
                        }
                    }
                    .frame(maxWidth: 350)
                    Toggle("Seguir este vídeo", isOn: Binding(
                        get: { video.follows },
                        set: { model.setFollowed($0, for: video.id) }
                    ))
                    .toggleStyle(.checkbox)
                    Spacer()
                    Button("Quitar enlace", role: .destructive, action: model.removeSelected)
                        .buttonStyle(.bordered)
                }
            }
            HStack(spacing: 10) {
                TextField("Pega el enlace del vídeo de TikTok", text: $model.link)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit(model.addLink)
                Button("Añadir vídeo", action: model.addLink)
                    .buttonStyle(.bordered)
                    .disabled(model.link.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            if let error = model.linkError {
                Label(error, systemImage: "exclamationmark.circle")
                    .font(.system(size: 12))
                    .foregroundStyle(.orange)
            }
        }
        .padding(14)
        .background(panelGradient.opacity(0.72), in: RoundedRectangle(cornerRadius: 13))
        .overlay(RoundedRectangle(cornerRadius: 13).stroke(metalGradient.opacity(0.27), lineWidth: 1))
    }

    private func metric(_ title: String, value: Int?, symbol: String) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 9) {
                Image(systemName: symbol)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(red)
                Text(title.uppercased())
                    .font(.system(size: 10, weight: .semibold))
                    .tracking(1.2)
                    .foregroundStyle(.white.opacity(0.58))
            }
            Text(value.map { numberFormat.string(from: NSNumber(value: $0)) ?? String($0) } ?? "—")
                .font(.system(size: 34, weight: .medium, design: .rounded).monospacedDigit())
                .foregroundStyle(.white)
                .contentTransition(.numericText())
        }
        .frame(maxWidth: .infinity, minHeight: 73, alignment: .leading)
        .padding(18)
        .background(panelGradient, in: RoundedRectangle(cornerRadius: 15))
        .overlay(RoundedRectangle(cornerRadius: 15).stroke(metalGradient.opacity(0.52), lineWidth: 1))
        .overlay(alignment: .top) {
            RoundedRectangle(cornerRadius: 15).fill(LinearGradient(colors: [.white.opacity(0.27), .clear], startPoint: .top, endPoint: .bottom))
                .frame(height: 1)
                .padding(.horizontal, 12)
        }
        .shadow(color: .black.opacity(0.28), radius: 14, x: 0, y: 9)
    }

    private func statusBlock(for video: SavedVideo) -> some View {
        let snapshot = model.selectedSnapshot
        let isLoading = model.activeQueries.contains(video.id)
        return VStack(alignment: .leading, spacing: 6) {
            if isLoading {
                Label("Consultando TikTok…", systemImage: "arrow.clockwise")
                    .foregroundStyle(.white.opacity(0.78))
            } else if let error = snapshot?.error {
                Label(error, systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
            } else if snapshot?.counts != nil {
                Label("Lectura disponible", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
            }
            Text(lastUpdatedText(snapshot?.lastSuccess))
                .foregroundStyle(.white.opacity(0.65))
        }
        .font(.system(size: 12))
        .padding(14)
        .background(panelGradient.opacity(0.72), in: RoundedRectangle(cornerRadius: 13))
        .overlay(RoundedRectangle(cornerRadius: 13).stroke(metalGradient.opacity(0.27), lineWidth: 1))
    }

    private func controls(for video: SavedVideo) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Text("Consultar cada")
                    .font(.system(size: 12))
                    .foregroundStyle(.white.opacity(0.66))
                Picker("Frecuencia", selection: Binding(
                    get: { model.intervalMinutes },
                    set: { model.setInterval($0) }
                )) {
                    Text("15 minutos").tag(15)
                    Text("30 minutos").tag(30)
                    Text("60 minutos").tag(60)
                }
                .labelsHidden()
                .frame(width: 140)

                Button {
                    if model.isMonitoring { model.stopMonitoring() }
                    else { model.startMonitoring() }
                } label: {
                    Label(model.isMonitoring ? "Pausar" : "Iniciar seguimiento", systemImage: model.isMonitoring ? "pause.fill" : "play.fill")
                }
                .buttonStyle(.bordered)
                .tint(red)
                .disabled(model.followedCount == 0)

                Button {
                    Task { await model.check(video) }
                } label: {
                    Label(model.activeQueries.contains(video.id) ? "Consultando…" : "Consultar ahora", systemImage: "arrow.clockwise")
                }
                .buttonStyle(.bordered)
                .disabled(model.activeQueries.contains(video.id))

                Spacer(minLength: 4)
                Button {
                    NSWorkspace.shared.open(video.url)
                } label: {
                    Label("Abrir vídeo", systemImage: "arrow.up.right.square")
                }
                .buttonStyle(.borderedProminent)
                .tint(red)
            }

            Text(monitorStatus)
                .font(.system(size: 11))
                .foregroundStyle(.white.opacity(0.62))
        }
        .padding(14)
        .background(panelGradient.opacity(0.68), in: RoundedRectangle(cornerRadius: 13))
        .overlay(RoundedRectangle(cornerRadius: 13).stroke(metalGradient.opacity(0.24), lineWidth: 1))
    }

    private var monitorStatus: String {
        if model.followedCount == 0 { return "Marca los vídeos que quieras seguir." }
        if model.isMonitoring {
            return model.followedCount == 1
                ? "Siguiendo 1 vídeo mientras la app esté abierta."
                : "Siguiendo \(model.followedCount) vídeos mientras la app esté abierta."
        }
        return "Seguimiento automático pausado."
    }

    private func lastUpdatedText(_ date: Date?) -> String {
        guard let date else {
            return "Todavía no hay una lectura válida."
        }
        return "Última lectura: " + date.formatted(date: .abbreviated, time: .shortened)
    }
}
