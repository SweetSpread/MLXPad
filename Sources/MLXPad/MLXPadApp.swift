import SwiftUI
import AppKit

// MARK: - Data Models

enum ModelRole: String, Codable, CaseIterable {
    case llm = "LLM"
    case drafter = "Drafter"
}

enum ModelBackend: String, Codable, CaseIterable {
    case auto = "auto"
    case mlxLM = "mlx_lm"
    case mlxVLM = "mlx_vlm"

    var label: String {
        switch self {
        case .auto: return "Auto"
        case .mlxLM: return "mlx_lm"
        case .mlxVLM: return "mlx_vlm"
        }
    }
}

enum MemoryProtectionMode: String, Codable, CaseIterable {
    case auto = "auto"
    case manual = "manual"
}

struct ResolvedMemoryOptions: Equatable {
    let kvBits: Int?
    let promptCacheSize: Int?
    let prefillStepSize: Int?
}

struct ModelMetadata: Equatable {
    let modelType: String?
    let hasVision: Bool
    let isVLMOnlyDrafter: Bool
    let sizeGB: Double

    static let empty = ModelMetadata(modelType: nil, hasVision: false, isVLMOnlyDrafter: false, sizeGB: 0)

    static let vlmOnlyDrafterTypes: Set<String> = [
        "gemma4_assistant",
        "gemma4_unified_assistant",
        "gemma4_dspark",
        "eagle3",
        "dspark",
        "laguna",
        "muse_glimmer_assistant",
        "bailing_hybrid_mtp",
        "mellum_mtp",
        "nemotron_h_mtp",
        "deepseek_v4_mtp",
        "deepseek_v4_dspark",
        "deepseek_v41_dspark",
        "ernie5_5_mtp",
        "mistral_large4_dspark",
        "glm4_moe_lite_mtp",
        "glm5_next_mtp",
        "glm_moe_dsa_mtp",
        "granite_docling_mtp",
        "hy_v4_mtp",
        "inkling_mtp",
        "inkling2_dspark",
        "qwen3_5_mtp",
        "qwen3_dspark",
        "qwen4_exp_mtp"
    ]

    static func load(from modelDir: URL) -> ModelMetadata {
        let configURL = modelDir.appendingPathComponent("config.json")
        guard let data = try? Data(contentsOf: configURL),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else {
            return .empty
        }

        let modelType = (json["model_type"] as? String)
            ?? (json["speculators_model_type"] as? String)
        let lowerType = (modelType ?? "").lowercased()

        let hasVision = json["vision_config"] != nil
            || lowerType.contains("_vl")
            || lowerType.hasSuffix("vl")
            || lowerType.contains("vlm")

        let isVLMOnlyDrafter = vlmOnlyDrafterTypes.contains(lowerType)
            || lowerType.contains("mtp")
            || lowerType.contains("dflash")
            || lowerType.contains("dspark")
            || lowerType.contains("eagle")
            || lowerType.contains("assistant")

        let fm = FileManager.default
        let fileURLs = (try? fm.contentsOfDirectory(
            at: modelDir,
            includingPropertiesForKeys: [.fileSizeKey],
            options: [.skipsHiddenFiles]
        )) ?? []
        let totalBytes = fileURLs.reduce(Int64(0)) { acc, url in
            guard url.pathExtension == "safetensors",
                  let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize
            else { return acc }
            return acc + Int64(size)
        }
        let sizeGB = Double(totalBytes) / (1024.0 * 1024.0 * 1024.0)

        return ModelMetadata(
            modelType: modelType,
            hasVision: hasVision,
            isVLMOnlyDrafter: isVLMOnlyDrafter,
            sizeGB: sizeGB
        )
    }
}

enum AppLanguage: String, Codable, CaseIterable {
    case system
    case ko
    case en

    var isKorean: Bool {
        switch self {
        case .ko: return true
        case .en: return false
        case .system:
            return (Locale.preferredLanguages.first ?? "en").hasPrefix("ko")
        }
    }
}

struct CustomCLIModel: Codable, Identifiable, Equatable {
    var id: UUID = UUID()
    var name: String
    var cmd: String
    var isEnabled: Bool = true
}

struct AppConfig: Codable {
    var modelsDirectory: String
    var port: Int
    var uvPath: String?
    var venvPythonPath: String?          // nil이면 자동 탐색
    var ttlMinutes: Int?                 // 기본값: 15 (0이면 자동 언로드 비활성화)
    var drafterMap: [String: String]     // [MainLLM: DrafterModel]
    var roleMap: [String: ModelRole]?    // [ModelName: .llm / .drafter]
    var backendMap: [String: ModelBackend]? // [ModelName: .auto / .mlxLM / .mlxVLM]
    var draftKindMap: [String: String]?     // 선택적 오버라이드 (nil이면 mlx_vlm 자동 감지)
    var draftBlockSizeMap: [String: Int]?   // 선택적 오버라이드 (nil이면 드래프터 기본값 사용)
    var isModelsExpanded: Bool?
    var isLogsExpanded: Bool?
    var language: AppLanguage?
    var memoryProtectionMode: MemoryProtectionMode?
    var kvBits: Int?
    var promptCacheSize: Int?
    var prefillStepSize: Int?
    var customModels: [CustomCLIModel]? = nil

    var effectiveTTLMinutes: Int {
        ttlMinutes ?? 15
    }

    var effectiveLanguage: AppLanguage {
        language ?? .system
    }

    var effectiveMemoryProtectionMode: MemoryProtectionMode {
        memoryProtectionMode ?? .auto
    }

    var effectiveVenvPythonPath: String {
        let fm = FileManager.default
        if let path = venvPythonPath, !path.isEmpty {
            return path
        }
        let home = fm.homeDirectoryForCurrentUser.path
        let candidates = [
            "\(home)/.mlxpad-venv/bin/python",
            "\(home)/.venv/bin/python",
            "\(home)/mlx-venv/bin/python",
            "\(home)/.local/share/uv/tools/mlx-lm/bin/python",
            "/opt/homebrew/bin/python3",
            "/usr/local/bin/python3",
            "/usr/bin/python3"
        ]
        if let found = candidates.first(where: { fm.isExecutableFile(atPath: $0) }) {
            return found
        }
        return "/opt/homebrew/bin/python3"
    }

    static var `default`: AppConfig {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let fm = FileManager.default
        let defaultModelsDir = fm.fileExists(atPath: "\(home)/Models") ? "\(home)/Models" : home
        return AppConfig(
            modelsDirectory: defaultModelsDir,
            port: 8080,
            uvPath: nil,
            venvPythonPath: nil,
            ttlMinutes: 15,
            drafterMap: [:],
            roleMap: [:],
            backendMap: [:],
            draftKindMap: nil,
            draftBlockSizeMap: nil,
            isModelsExpanded: true,
            isLogsExpanded: true,
            language: .system,
            memoryProtectionMode: .auto,
            kvBits: nil,
            promptCacheSize: nil,
            prefillStepSize: nil
        )
    }
}

struct LlamaSwapRunningResponse: Codable {
    struct RunningEntry: Codable {
        let model: String
        let state: String?
    }
    let running: [RunningEntry]
}

enum ServerStatus: Equatable {
    case stopped
    case starting
    case running
    case stopping

    var label: String {
        label(lang: .system)
    }

    func label(lang: AppLanguage = .system) -> String {
        let ko = lang.isKorean
        switch self {
        case .stopped: return ko ? "중지됨" : "Stopped"
        case .starting: return ko ? "시작 중..." : "Starting..."
        case .running: return ko ? "실행 중" : "Running"
        case .stopping: return ko ? "종료 중..." : "Stopping..."
        }
    }

    var color: Color {
        switch self {
        case .stopped: return .secondary
        case .starting, .stopping: return .orange
        case .running: return .green
        }
    }
}

nonisolated func terminateSwapProcesses(on port: Int, proxyPort: Int = 18080) {
    guard (1024...65535).contains(port) else { return }
    let script = """
    pkill -f "llama-swap.*mlxpad/config.yaml" 2>/dev/null || true
    pkill -f "request_logger_proxy.py" 2>/dev/null || true
    pkill -f "muse_glimmer_batching_worker" 2>/dev/null || true
    for target_port in \(port) \(proxyPort); do
        for pid in $(lsof -ti :$target_port 2>/dev/null); do
            cmd=$(ps -p "$pid" -o args= 2>/dev/null)
            if echo "$cmd" | grep -Eq "llama-swap|mlx_lm|mlx_vlm|request_logger_proxy|muse[-_]inference"; then
                kill -9 "$pid" 2>/dev/null || true
            fi
        done
    done
    """
    let cleanup = Process()
    cleanup.executableURL = URL(fileURLWithPath: "/bin/sh")
    cleanup.arguments = ["-c", script]
    try? cleanup.run()
    cleanup.waitUntilExit()
}

struct SystemMemoryInfo: Equatable {
    static func == (lhs: Self, rhs: Self) -> Bool {
        Int(lhs.usedGB * 10) == Int(rhs.usedGB * 10) &&
        Int(lhs.compressedGB * 10) == Int(rhs.compressedGB * 10) &&
        Int(lhs.swapGB * 10) == Int(rhs.swapGB * 10) &&
        lhs.pressureLevel == rhs.pressureLevel
    }

    let usedGB: Double
    let totalGB: Double
    let compressedGB: Double
    let swapGB: Double
    let pressureLevel: Int32 // 1: 정상, 2: 주의, 4: 위험

    var pressureLabel: String {
        pressureLabel(lang: .system)
    }

    func pressureLabel(lang: AppLanguage) -> String {
        let ko = lang.isKorean
        switch pressureLevel {
        case 2: return ko ? "주의" : "Warning"
        case 4: return ko ? "위험" : "Critical"
        default: return ko ? "정상" : "Normal"
        }
    }

    var pressureColor: Color {
        switch pressureLevel {
        case 2: return .orange
        case 4: return .red
        default: return .green
        }
    }
    var ramColor: Color {
        let ratio = totalGB > 0 ? (usedGB / totalGB) : 0
        if ratio >= 0.85 { return .red }
        if ratio >= 0.70 { return .orange }
        return .secondary
    }

    var compressedColor: Color {
        if compressedGB >= 10.0 { return .red }
        if compressedGB >= 4.0 { return .orange }
        return .secondary
    }

    var swapColor: Color {
        if swapGB >= 4.0 { return .red }
        if swapGB >= 1.0 { return .orange }
        return .secondary
    }

    static func current() -> SystemMemoryInfo {
        let totalBytes = Double(ProcessInfo.processInfo.physicalMemory)
        let pageSize = Double(getpagesize())

        // 1. VM 통계 (Active + Wired + Compressed)
        var vmStats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.size / MemoryLayout<integer_t>.size)
        let result = withUnsafeMutablePointer(to: &vmStats) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
            }
        }

        var usedBytes: Double = 0
        var compressedBytes: Double = 0
        if result == KERN_SUCCESS {
            let active = Double(vmStats.active_count) * pageSize
            let wired = Double(vmStats.wire_count) * pageSize
            compressedBytes = Double(vmStats.compressor_page_count) * pageSize
            usedBytes = active + wired + compressedBytes
        }

        // 2. Swap 사용량
        var swap = xsw_usage()
        var swapSize = MemoryLayout<xsw_usage>.size
        var swapBytes: Double = 0
        if sysctlbyname("vm.swapusage", &swap, &swapSize, nil, 0) == 0 {
            swapBytes = Double(swap.xsu_used)
        }

        // 3. 커널 메모리 압박도
        var pressure: Int32 = 1
        var pressureSize = MemoryLayout<Int32>.size
        sysctlbyname("kern.memorystatus_vm_pressure_level", &pressure, &pressureSize, nil, 0)

        let gb = 1024.0 * 1024.0 * 1024.0
        return SystemMemoryInfo(
            usedGB: usedBytes / gb,
            totalGB: totalBytes / gb,
            compressedGB: compressedBytes / gb,
            swapGB: swapBytes / gb,
            pressureLevel: pressure
        )
    }
}

// MARK: - Token Usage Telemetry

struct TokenUsageMetrics: Decodable, Equatable {
    let endpoint: String
    let model: String?
    let status: Int
    let stream: Bool
    let prompt: Int?
    let completion: Int?
    let total: Int?
    let cached: Int?
    let ttft_ms: Double?
    let decode_ms: Double?
    let total_ms: Double
    let aborted: Bool?

    var hasUsage: Bool {
        prompt != nil || completion != nil || total != nil
    }

    var effectiveTotal: Int {
        total ?? ((prompt ?? 0) + (completion ?? 0))
    }

    var tokensPerSecond: Double? {
        guard stream,
              !(aborted ?? false),
              let completion, completion >= 2,
              let decodeMs = decode_ms, decodeMs >= 100
        else { return nil }
        return Double(completion) / (decodeMs / 1000.0)
    }

    var displayDurationSeconds: Double {
        max(0, total_ms / 1000.0)
    }
}

struct TokenUsageSummary: Equatable {
    var totalPrompt: Int = 0
    var totalCompletion: Int = 0
    var totalCached: Int = 0
    var totalTokens: Int = 0
    var requestCount: Int = 0

    mutating func add(_ metrics: TokenUsageMetrics) {
        totalPrompt += metrics.prompt ?? 0
        totalCompletion += metrics.completion ?? 0
        totalCached += metrics.cached ?? 0
        totalTokens += metrics.effectiveTotal
        requestCount += 1
    }
}

func formatTokenCount(_ count: Int) -> String {
    if count < 1_000 {
        return "\(count)"
    } else if count < 1_000_000 {
        let val = Double(count) / 1_000.0
        let formatted = String(format: "%.1f", val)
        let clean = formatted.hasSuffix(".0") ? String(formatted.dropLast(2)) : formatted
        return "\(clean)k"
    } else {
        let val = Double(count) / 1_000_000.0
        let formatted = String(format: "%.2f", val)
        let clean = formatted.hasSuffix(".00") ? String(formatted.dropLast(3)) : formatted
        return "\(clean)M"
    }
}

// MARK: - Server & State Manager

@MainActor
final class MLXServerStore: ObservableObject {
    @Published var config: AppConfig
    @Published var availableModels: [String] = []
    @Published var modelMetadata: [String: ModelMetadata] = [:]
    @Published var status: ServerStatus = .stopped
    @Published var activeModel: String? = nil
    @Published var activeDrafter: String? = nil
    @Published var serverPID: Int32? = nil
    @Published var logs: String = ""
    @Published var autoScroll: Bool = true
    @Published var selectedFilter: String = "all"
    @Published var isModelsExpanded: Bool = true
    @Published var isLogsExpanded: Bool = true
    @Published var showMemorySettings: Bool = false
    @Published var showTokenDetails: Bool = false
    @Published var isSwappingModel: Bool = false
    @Published var memoryInfo: SystemMemoryInfo = .current()
    @Published var lastTokenMetrics: TokenUsageMetrics? = nil
    @Published var sessionTokenSummary: TokenUsageSummary = TokenUsageSummary()
    @Published var modelTokenSummaries: [String: TokenUsageSummary] = [:]


    private var process: Process?
    private var outputPipe: Pipe?
    private var healthTask: Task<Void, Never>?
    private var pollTask: Task<Void, Never>?
    private var registeredModels: Set<String> = []

    private let proxyPort: Int = 18080
    private let metricsPrefix: String = "[MLXPad-METRICS] "
    private var proxyProcess: Process?
    private var proxyPipe: Pipe?
    private var proxyStdoutBuffer: String = ""

    private let configURL: URL
    private let yamlConfigURL: URL

    private var memoryTask: Task<Void, Never>?

    init() {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let appDir = appSupport.appendingPathComponent("MLXPad", isDirectory: true)
        try? FileManager.default.createDirectory(at: appDir, withIntermediateDirectories: true)
        self.configURL = appDir.appendingPathComponent("config.json")

        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let swapDir = URL(fileURLWithPath: "\(home)/.config/mlxpad", isDirectory: true)
        try? FileManager.default.createDirectory(at: swapDir, withIntermediateDirectories: true)
        self.yamlConfigURL = swapDir.appendingPathComponent("config.yaml")

        if let data = try? Data(contentsOf: configURL),
           let loaded = try? JSONDecoder().decode(AppConfig.self, from: data) {
            self.config = loaded
            self.isModelsExpanded = loaded.isModelsExpanded ?? true
            self.isLogsExpanded = loaded.isLogsExpanded ?? true
        } else {
            self.config = .default
        }

        scanModels()
        startMemoryMonitoring()
    }

    func toggleModelsSection() {
        withAnimation(.easeInOut(duration: 0.2)) {
            isModelsExpanded.toggle()
        }
        config.isModelsExpanded = isModelsExpanded
        saveConfig()
    }

    func toggleLogsSection() {
        withAnimation(.easeInOut(duration: 0.2)) {
            isLogsExpanded.toggle()
        }
        config.isLogsExpanded = isLogsExpanded
        saveConfig()
    }

    func t(_ ko: String, _ en: String) -> String {
        config.effectiveLanguage.isKorean ? ko : en
    }

    func setLanguage(_ lang: AppLanguage) {
        config.language = lang
        saveConfig()
        objectWillChange.send()
    }

    private func startMemoryMonitoring() {
        memoryTask?.cancel()
        memoryTask = Task { [self] in
            while !Task.isCancelled {
                let latest = SystemMemoryInfo.current()
                if latest != self.memoryInfo {
                    self.memoryInfo = latest
                }
                try? await Task.sleep(nanoseconds: 2_000_000_000)
            }
        }
    }

    private func resolveRequestLoggerScript() -> String? {
        if let bundledURL = Bundle.main.url(forResource: "request_logger_proxy", withExtension: "py"),
           FileManager.default.fileExists(atPath: bundledURL.path) {
            return bundledURL.path
        }

        let cwdScriptURL = URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            .appendingPathComponent("Resources/request_logger_proxy.py")
        if FileManager.default.fileExists(atPath: cwdScriptURL.path) {
            return cwdScriptURL.path
        }

        return nil
    }

    private func startRequestLoggerProxy() {
        guard let scriptPath = resolveRequestLoggerScript() else {
            appendLog("⚠️ [MLXPad] request_logger_proxy.py를 찾지 못해 18080 프록시를 생략합니다.\n")
            return
        }

        let pythonCandidates = [
            (config.effectiveVenvPythonPath as NSString).expandingTildeInPath,
            "/opt/homebrew/bin/python3",
            "/usr/local/bin/python3",
            "/usr/bin/python3"
        ]
        guard let pythonBin = pythonCandidates.first(where: { FileManager.default.isExecutableFile(atPath: $0) }) else {
            appendLog("⚠️ [MLXPad] python3 실행 파일을 찾지 못해 18080 프록시를 생략합니다.\n")
            return
        }

        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: pythonBin)
        proc.arguments = [scriptPath, String(proxyPort), String(config.port)]

        var env = ProcessInfo.processInfo.environment
        env["PYTHONUNBUFFERED"] = "1"
        proc.environment = env

        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = pipe

        pipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard !data.isEmpty, let str = String(data: data, encoding: .utf8) else { return }
            let target = self
            Task { @MainActor in
                target?.handleProxyOutput(str)
            }
        }

        proc.terminationHandler = { [weak self] _ in
            let target = self
            Task { @MainActor in
                if let strongSelf = target {
                    strongSelf.flushProxyStdoutBuffer()
                    strongSelf.proxyPipe?.fileHandleForReading.readabilityHandler = nil
                    strongSelf.proxyProcess = nil
                    strongSelf.proxyPipe = nil
                }
            }
        }

        do {
            self.proxyStdoutBuffer = ""
            try proc.run()
            self.proxyProcess = proc
            self.proxyPipe = pipe
            appendLog("🛰 [MLXPad] 요청 로깅 프록시 시작 (127.0.0.1:\(proxyPort) -> 127.0.0.1:\(config.port))\n")
        } catch {
            appendLog("⚠️ [MLXPad] 로깅 프록시 시작 실패: \(error.localizedDescription)\n")
        }
    }

    var llmModels: [String] {
        availableModels.filter { role(for: $0) == .llm }
    }

    var drafterModels: [String] {
        availableModels.filter { role(for: $0) == .drafter }
    }

    var activeCustomModels: [CustomCLIModel] {
        var seen = Set(llmModels)
        var result: [CustomCLIModel] = []
        for entry in (config.customModels ?? []) {
            let name = entry.name.trimmingCharacters(in: .whitespacesAndNewlines)
            let cmd = entry.cmd.trimmingCharacters(in: .whitespacesAndNewlines)
            guard entry.isEnabled, !name.isEmpty, !cmd.isEmpty, !seen.contains(name) else { continue }
            seen.insert(name)
            result.append(entry)
        }
        return result
    }

    func addMuseInferencePreset() {
        let panel = NSOpenPanel()
        panel.title = t("muse-inference 실행 파일 선택", "Select muse-inference binary")
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.showsHiddenFiles = true

        if panel.runModal() == .OK, let selected = panel.url {
            let escapedPath = selected.path.contains(" ") ? "\"\(selected.path)\"" : selected.path
            let cmd = "\(escapedPath) serve --host 127.0.0.1 --port ${PORT} --context 65536 --concurrency 2"
            var list = config.customModels ?? []
            list.append(CustomCLIModel(name: "glimmer_1_5", cmd: cmd, isEnabled: true))
            config.customModels = list
            saveConfig()
        }
    }

    func addEmptyCustomModel() {
        var list = config.customModels ?? []
        list.append(CustomCLIModel(name: "custom_model", cmd: "", isEnabled: true))
        config.customModels = list
        saveConfig()
    }

    func updateCustomModel(id: UUID, name: String? = nil, cmd: String? = nil, isEnabled: Bool? = nil) {
        guard var list = config.customModels,
              let idx = list.firstIndex(where: { $0.id == id }) else { return }
        if let name { list[idx].name = name }
        if let cmd { list[idx].cmd = cmd }
        if let isEnabled { list[idx].isEnabled = isEnabled }
        config.customModels = list
        saveConfig()
    }

    func removeCustomModel(id: UUID) {
        guard var list = config.customModels else { return }
        list.removeAll { $0.id == id }
        config.customModels = list.isEmpty ? nil : list
        saveConfig()
    }

    func role(for model: String) -> ModelRole {
        if let saved = config.roleMap?[model] {
            return saved
        }
        if modelMetadata[model]?.isVLMOnlyDrafter == true {
            return .drafter
        }
        let lower = model.lowercased()
        if lower.contains("assistant") || lower.contains("draft") || lower.contains("-0.5b") || lower.contains("-1b") || lower.contains("-2b") {
            return .drafter
        }
        return .llm
    }

    func backendPreference(for model: String) -> ModelBackend {
        config.backendMap?[model] ?? .auto
    }

    func setBackend(for model: String, to backend: ModelBackend) {
        var map = config.backendMap ?? [:]
        if backend == .auto {
            map.removeValue(forKey: model)
        } else {
            map[model] = backend
        }
        config.backendMap = map
        saveConfig()
    }

    func isVLMOnlyDrafter(_ drafterName: String) -> Bool {
        if let meta = modelMetadata[drafterName], meta.isVLMOnlyDrafter {
            return true
        }
        let lower = drafterName.lowercased()
        return lower.contains("assistant")
            || lower.contains("mtp")
            || lower.contains("dflash")
            || lower.contains("dspark")
            || lower.contains("eagle")
    }

    /// 모델의 실제 실행 백엔드를 결정합니다.
    /// `mlx-lm`은 `gemma4_assistant` 등 MTP/DFlash/Eagle3 Drafter를 지원하지 않으므로 해당 조합은 `mlx_vlm`으로 강제합니다.
    func effectiveBackend(for model: String) -> (backend: ModelBackend, isLockedToVLM: Bool, lockReason: String?) {
        let drafterName = config.drafterMap[model] ?? ""
        let pref = backendPreference(for: model)

        if !drafterName.isEmpty {
            if isVLMOnlyDrafter(drafterName) {
                let reason = modelMetadata[drafterName]?.modelType ?? drafterName
                return (.mlxVLM, true, reason)
            }
            // 일반 Causal LM Drafter가 연결된 경우: 명시적 mlx_lm 선택 시에만 mlx_lm 허용, Auto는 기존 호환성상 mlx_vlm 유지
            if pref == .mlxLM {
                return (.mlxLM, false, nil)
            }
            return (.mlxVLM, false, nil)
        }

        switch pref {
        case .mlxVLM:
            return (.mlxVLM, false, nil)
        case .mlxLM, .auto:
            return (.mlxLM, false, nil)
        }
    }

    func setMemoryProtectionMode(_ mode: MemoryProtectionMode) {
        config.memoryProtectionMode = mode
        saveConfig()
        objectWillChange.send()
    }

    func setKVBits(_ bits: Int?) {
        config.kvBits = bits
        saveConfig()
        objectWillChange.send()
    }

    func setPromptCacheSize(_ size: Int?) {
        config.promptCacheSize = size
        saveConfig()
        objectWillChange.send()
    }

    func setPrefillStepSize(_ step: Int?) {
        config.prefillStepSize = step
        saveConfig()
        objectWillChange.send()
    }

    func resolvedMemoryOptions(for model: String, backend: ModelBackend, hasDrafter: Bool) -> ResolvedMemoryOptions {
        if config.effectiveMemoryProtectionMode == .manual {
            // mlx-vlm #2093: avoid --kv-bits when paired with a drafter
            let kvBits = (backend == .mlxVLM && hasDrafter) ? nil : config.kvBits
            let promptCacheSize = (backend == .mlxLM) ? config.promptCacheSize : nil
            return ResolvedMemoryOptions(
                kvBits: kvBits,
                promptCacheSize: promptCacheSize,
                prefillStepSize: config.prefillStepSize
            )
        }

        let totalRAMGB = Double(ProcessInfo.processInfo.physicalMemory) / (1024.0 * 1024.0 * 1024.0)
        let modelGB = modelMetadata[model]?.sizeGB ?? 0
        let drafterGB = hasDrafter ? (modelMetadata[config.drafterMap[model] ?? ""]?.sizeGB ?? 0) : 0
        let ratio = totalRAMGB > 0 ? ((modelGB + drafterGB) / totalRAMGB) : 0

        if ratio >= 0.55 {
            let kvBits = (backend == .mlxVLM && hasDrafter) ? nil : 8
            let promptCacheSize = (backend == .mlxLM) ? 1 : nil
            return ResolvedMemoryOptions(kvBits: kvBits, promptCacheSize: promptCacheSize, prefillStepSize: 512)
        } else if ratio >= 0.35 {
            let promptCacheSize = (backend == .mlxLM) ? 2 : nil
            return ResolvedMemoryOptions(kvBits: nil, promptCacheSize: promptCacheSize, prefillStepSize: 512)
        } else {
            let promptCacheSize = (backend == .mlxLM) ? 4 : nil
            return ResolvedMemoryOptions(kvBits: nil, promptCacheSize: promptCacheSize, prefillStepSize: nil)
        }
    }

    func setRole(for model: String, to newRole: ModelRole) {
        var map = config.roleMap ?? [:]
        map[model] = newRole
        config.roleMap = map

        if newRole == .llm {
            for (mainModel, drafter) in config.drafterMap where drafter == model {
                config.drafterMap.removeValue(forKey: mainModel)
            }
        } else {
            config.drafterMap.removeValue(forKey: model)
        }
        saveConfig()
    }

    func saveConfig() {
        if let data = try? JSONEncoder().encode(config) {
            try? data.write(to: configURL)
        }
    }

    func updatePort(_ newPortString: String) {
        let digits = newPortString.filter { $0.isNumber }
        guard let newPort = Int(digits), (1024...65535).contains(newPort) else { return }
        config.port = newPort
        saveConfig()
    }

    func updateTTL(_ newTTLString: String) {
        let digits = newTTLString.filter { $0.isNumber }
        if digits.isEmpty {
            config.ttlMinutes = 0
        } else if let minutes = Int(digits), (0...1440).contains(minutes) {
            config.ttlMinutes = minutes
        }
        saveConfig()
    }

    func scanModels() {
        let fm = FileManager.default
        let rootURL = URL(fileURLWithPath: (config.modelsDirectory as NSString).expandingTildeInPath).standardizedFileURL

        guard let enumerator = fm.enumerator(
            at: rootURL,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else {
            availableModels = []
            return
        }

        var foundModels: [String] = []
        var foundMetadata: [String: ModelMetadata] = [:]
        let rootPath = rootURL.path.hasSuffix("/") ? rootURL.path : rootURL.path + "/"

        for case let fileURL as URL in enumerator {
            guard (try? fileURL.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true else { continue }

            let modelConfigURL = fileURL.appendingPathComponent("config.json")
            if fm.fileExists(atPath: modelConfigURL.path) {
                let contents = (try? fm.contentsOfDirectory(atPath: fileURL.path)) ?? []
                let hasSafetensors = contents.contains { $0.hasSuffix(".safetensors") }
                if hasSafetensors {
                    let relativePath = fileURL.path.replacingOccurrences(of: rootPath, with: "")
                    foundModels.append(relativePath)
                    foundMetadata[relativePath] = ModelMetadata.load(from: fileURL)
                }
                enumerator.skipDescendants()
            }
        }

        modelMetadata = foundMetadata
        availableModels = foundModels.sorted()

        var map = config.roleMap ?? [:]
        var changed = false
        for model in availableModels where map[model] == nil {
            map[model] = role(for: model)
            changed = true
        }
        if changed {
            config.roleMap = map
            saveConfig()
        }
    }

    func selectModelsDirectory() {
        let panel = NSOpenPanel()
        panel.title = "MLX 모델 상위 폴더 선택"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.directoryURL = URL(fileURLWithPath: (config.modelsDirectory as NSString).expandingTildeInPath)

        if panel.runModal() == .OK, let selected = panel.url {
            config.modelsDirectory = selected.path
            saveConfig()
            scanModels()
        }
    }

    func setDrafter(for model: String, drafter: String) {
        if drafter.isEmpty {
            config.drafterMap.removeValue(forKey: model)
        } else {
            config.drafterMap[model] = drafter
        }
        saveConfig()
    }

    // MARK: - llama-swap config.yaml Generation

    private func resolveLlamaSwapBinary() -> String? {
        let candidates = [
            "/opt/homebrew/bin/llama-swap",
            "/usr/local/bin/llama-swap"
        ]
        return candidates.first { FileManager.default.isExecutableFile(atPath: $0) }
    }

    func generateConfigYAML() throws {
        let baseDir = (config.modelsDirectory as NSString).expandingTildeInPath
        let pythonBin = (config.effectiveVenvPythonPath as NSString).expandingTildeInPath
        let ttlSeconds = max(0, config.effectiveTTLMinutes * 60)

        var lines: [String] = [
            "# Auto-generated by MLXPad",
            "healthCheckTimeout: 120",
            "logLevel: info",
            "logToStdout: \"proxy,http\"",
            "",
            "models:"
        ]

        for modelName in llmModels {
            let modelPath = "\(baseDir)/\(modelName)"
            let drafterName = config.drafterMap[modelName] ?? ""
            let hasDrafter = !drafterName.isEmpty
            let resolved = effectiveBackend(for: modelName)
            let memOpts = resolvedMemoryOptions(for: modelName, backend: resolved.backend, hasDrafter: hasDrafter)

            lines.append("  \"\(modelName)\":")
            lines.append("    useModelName: \"\(modelPath)\"")
            if ttlSeconds > 0 {
                lines.append("    ttl: \(ttlSeconds)")
            }

            if resolved.backend == .mlxLM {
                lines.append("    cmd: >")
                lines.append("      \(pythonBin) -m mlx_lm server")
                lines.append("      --model \"\(modelPath)\"")
                if !drafterName.isEmpty {
                    let drafterPath = "\(baseDir)/\(drafterName)"
                    lines.append("      --draft-model \"\(drafterPath)\"")
                }
                if let prefill = memOpts.prefillStepSize {
                    lines.append("      --prefill-step-size \(prefill)")
                }
                if let cacheSize = memOpts.promptCacheSize {
                    lines.append("      --prompt-cache-size \(cacheSize)")
                }
                if let kv = memOpts.kvBits {
                    lines.append("      --kv-bits \(kv)")
                }
                let isGlimmerModel = modelName.lowercased().contains("glimmer")
                    || (modelMetadata[modelName]?.modelType?.lowercased().contains("glimmer") == true)
                if isGlimmerModel {
                    lines.append("      --chat-template-args '{\"reasoning_effort\":\"low\",\"reasoning_strength\":\"low\"}'")
                } else {
                    lines.append("      --chat-template-args '{\"enable_thinking\":false}'")
                }
                lines.append("      --host 127.0.0.1")
                lines.append("      --port ${PORT}")
            } else {
                lines.append("    cmd: >")
                lines.append("      \(pythonBin) -m mlx_vlm.server")
                lines.append("      --model \"\(modelPath)\"")
                if !drafterName.isEmpty {
                    let drafterPath = "\(baseDir)/\(drafterName)"
                    lines.append("      --draft-model \"\(drafterPath)\"")
                    if let customKind = config.draftKindMap?[modelName], !customKind.isEmpty {
                        lines.append("      --draft-kind \(customKind)")
                    }
                    if let customBlockSize = config.draftBlockSizeMap?[modelName], customBlockSize > 0 {
                        lines.append("      --draft-block-size \(customBlockSize)")
                    }
                }
                if let prefill = memOpts.prefillStepSize {
                    lines.append("      --prefill-step-size \(prefill)")
                }
                if let kv = memOpts.kvBits {
                    lines.append("      --kv-bits \(kv)")
                }
                lines.append("      --host 127.0.0.1")
                lines.append("      --port ${PORT}")
            }
            lines.append("")
        }

        let customEntries = activeCustomModels
        for entry in customEntries {
            let safeName = entry.name
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .replacingOccurrences(of: "\"", with: "\\\"")
            let cleanCmd = entry.cmd
                .replacingOccurrences(of: "\r\n", with: " ")
                .replacingOccurrences(of: "\n", with: " ")
                .trimmingCharacters(in: .whitespacesAndNewlines)

            lines.append("  \"\(safeName)\":")
            lines.append("    proxy: \"http://127.0.0.1:${PORT}\"")
            if ttlSeconds > 0 {
                lines.append("    ttl: \(ttlSeconds)")
            }
            lines.append("    cmd: >")
            lines.append("      \(cleanCmd)")
            lines.append("")
        }

        let yamlContent = lines.joined(separator: "\n")
        try yamlContent.write(to: yamlConfigURL, atomically: true, encoding: .utf8)
        let customNames = customEntries.map { $0.name.trimmingCharacters(in: .whitespacesAndNewlines) }
        self.registeredModels = Set(llmModels + customNames)
        let totalCount = llmModels.count + customNames.count
        let memModeLabel = config.effectiveMemoryProtectionMode == .auto ? "Auto" : "Manual"
        appendLog("📄 [MLXPad] config.yaml 생성 완료 (\(totalCount)개 모델, TTL: \(config.effectiveTTLMinutes)분, 메모리 보호: \(memModeLabel))\n")
    }

    // MARK: - Daemon Control

    func startDaemon() {
        Task { [self] in
            await self.startDaemonSync()
        }
    }

    func startDaemonSync() async {
        if status != .stopped {
            await stopServerSync()
        }

        scanModels()
        guard !llmModels.isEmpty || !activeCustomModels.isEmpty else {
            appendLog("❌ [MLXPad] 등록할 LLM 모델이 없습니다. 모델 폴더나 Custom CLI 설정을 확인하세요.\n")
            return
        }

        guard let binary = resolveLlamaSwapBinary() else {
            appendLog("❌ [MLXPad] llama-swap을 찾을 수 없습니다. (brew install mostlygeek/llama-swap/llama-swap)\n")
            return
        }

        do {
            try generateConfigYAML()
        } catch {
            appendLog("❌ [MLXPad] config.yaml 저장 실패: \(error.localizedDescription)\n")
            return
        }

        status = .starting
        activeModel = nil
        activeDrafter = nil

        let args = [
            "--config", yamlConfigURL.path,
            "--listen", "127.0.0.1:\(config.port)"
        ]

        appendLog("\n▶ [MLXPad] llama-swap 데몬 시작\n")
        appendLog("$ \(binary) \(args.joined(separator: " "))\n\n")

        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: binary)
        proc.arguments = args

        var env = ProcessInfo.processInfo.environment
        let currentPath = env["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin"
        env["PATH"] = "/opt/homebrew/bin:/usr/local/bin:\(currentPath)"
        env["PYTHONUNBUFFERED"] = "1"
        proc.environment = env

        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = pipe

        pipe.fileHandleForReading.readabilityHandler = { [weak self] handle in
            let data = handle.availableData
            guard !data.isEmpty, let str = String(data: data, encoding: .utf8) else { return }
            let target = self
            Task { @MainActor in
                target?.appendLog(str)
            }
        }

        proc.terminationHandler = { [weak self] finishedProc in
            let target = self
            let exitCode = finishedProc.terminationStatus
            Task { @MainActor in
                guard let strongSelf = target else { return }
                strongSelf.outputPipe?.fileHandleForReading.readabilityHandler = nil
                strongSelf.healthTask?.cancel()
                strongSelf.pollTask?.cancel()
                strongSelf.appendLog("\n■ [MLXPad] llama-swap 종료됨 (Exit Code: \(exitCode))\n")
                strongSelf.status = .stopped
                strongSelf.activeModel = nil
                strongSelf.activeDrafter = nil
                strongSelf.serverPID = nil
                strongSelf.process = nil
                strongSelf.registeredModels.removeAll()
            }
        }

        do {
            try proc.run()
            self.process = proc
            self.outputPipe = pipe
            self.serverPID = proc.processIdentifier
            self.startHealthCheck()
            startRequestLoggerProxy()
        } catch {
            self.appendLog("❌ 실행 실패: \(error.localizedDescription)\n")
            self.status = .stopped
        }
    }

    func loadModel(_ modelName: String) {
        Task { [self] in
            if self.status == .stopped {
                await self.startDaemonSync()
                // 데몬이 /running 응답을 줄 때까지 최대 5초 대기
                for _ in 0..<10 {
                    if self.status == .running { break }
                    try? await Task.sleep(nanoseconds: 500_000_000)
                }
            }
            guard self.status == .running else { return }

            if !self.registeredModels.isEmpty && !self.registeredModels.contains(modelName) {
                self.appendLog(self.t(
                    "⚠️ [MLXPad] 실행 중인 llama-swap의 config.yaml에 새 모델이 아직 등록되지 않았습니다. '설정 반영 재시작'을 이용해 주세요. (\(modelName))\n",
                    "⚠️ [MLXPad] Model is not registered in the running llama-swap config.yaml yet. Please click 'Restart' to apply changes. (\(modelName))\n"
                ))
                return
            }

            self.isSwappingModel = true
            defer { self.isSwappingModel = false }

            self.appendLog("\n🔄 [MLXPad] 모델 로드/전환 요청: \(modelName)\n")
            guard let url = URL(string: "http://127.0.0.1:\(self.config.port)/v1/chat/completions") else { return }

            var req = URLRequest(url: url)
            req.httpMethod = "POST"
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.timeoutInterval = 180

            let payload: [String: Any] = [
                "model": modelName,
                "messages": [["role": "user", "content": "hi"]],
                "max_tokens": 1
            ]
            req.httpBody = try? JSONSerialization.data(withJSONObject: payload)

            let maxAttempts = 90
            for attempt in 1...maxAttempts {
                do {
                    let (_, response) = try await URLSession.shared.data(for: req)
                    if let http = response as? HTTPURLResponse {
                        if http.statusCode == 200 {
                            await self.fetchRunningModels()
                            self.appendLog("✅ [MLXPad] 모델 로드 완료: \(modelName)\n")
                            return
                        } else if http.statusCode == 503 && attempt < maxAttempts {
                            if attempt == 1 || attempt % 5 == 0 {
                                self.appendLog("⏳ [MLXPad] 모델 가중치 로딩 대기 중... (\(attempt)/\(maxAttempts)s)\n")
                            }
                            try? await Task.sleep(nanoseconds: 1_000_000_000)
                            continue
                        } else {
                            self.appendLog("⚠️ [MLXPad] 모델 로드 응답 오류 (HTTP \(http.statusCode), \(modelName))\n")
                            return
                        }
                    }
                } catch {
                    self.appendLog("❌ [MLXPad] 모델 로드 실패: \(error.localizedDescription)\n")
                    return
                }
            }
        }
    }

    func stopServer() {
        Task { [self] in
            await self.stopServerSync()
        }
    }

    func stopServerSync() async {
        guard status != .stopped else { return }
        status = .stopping
        healthTask?.cancel()
        pollTask?.cancel()
        appendLog("\n⏹ [MLXPad] llama-swap 중지 요청 중...\n")

        if let proxyProc = proxyProcess, proxyProc.isRunning {
            proxyProc.terminate()
            try? await Task.sleep(nanoseconds: 300_000_000)
            if proxyProc.isRunning {
                kill(proxyProc.processIdentifier, SIGKILL)
            }
        }
        proxyPipe?.fileHandleForReading.readabilityHandler = nil
        proxyProcess = nil
        proxyPipe = nil

        if let proc = process, proc.isRunning {
            proc.terminate()
            try? await Task.sleep(nanoseconds: 800_000_000)
            if proc.isRunning {
                kill(proc.processIdentifier, SIGKILL)
            }
        }

        terminateSwapProcesses(on: config.port)

        try? await Task.sleep(nanoseconds: 400_000_000)
        status = .stopped
        activeModel = nil
        activeDrafter = nil
        serverPID = nil
        process = nil
        registeredModels.removeAll()
    }

    private func startHealthCheck() {
        healthTask?.cancel()
        let port = config.port
        healthTask = Task { [self] in
            guard let url = URL(string: "http://127.0.0.1:\(port)/running") else { return }
            for _ in 0..<40 {
                if Task.isCancelled { return }
                if let (_, response) = try? await URLSession.shared.data(from: url),
                   let http = response as? HTTPURLResponse, http.statusCode == 200 {
                    if self.status == .starting {
                        self.status = .running
                        self.appendLog("✅ [MLXPad] llama-swap 준비 완료 (http://127.0.0.1:\(port))\n")
                        self.startRunningPolling()
                    }
                    return
                }
                try? await Task.sleep(nanoseconds: 250_000_000)
            }
        }
    }

    private func startRunningPolling() {
        pollTask?.cancel()
        pollTask = Task { [self] in
            while !Task.isCancelled && self.status == .running {
                await self.fetchRunningModels()
                try? await Task.sleep(nanoseconds: 2_000_000_000)
            }
        }
    }

    private func fetchRunningModels() async {
        guard status == .running,
              let url = URL(string: "http://127.0.0.1:\(config.port)/running") else { return }

        do {
            let (data, response) = try await URLSession.shared.data(from: url)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200 else { return }
            let decoded = try JSONDecoder().decode(LlamaSwapRunningResponse.self, from: data)
            let loaded = decoded.running.first?.model
            self.activeModel = loaded
            if let loaded, let drafter = self.config.drafterMap[loaded], !drafter.isEmpty {
                self.activeDrafter = drafter
            } else {
                self.activeDrafter = nil
            }
        } catch {
            // 폴링 일시 실패 무시
        }
    }

    func clearLogs() {
        logs = ""
    }

    func resetTokenUsage() {
        lastTokenMetrics = nil
        sessionTokenSummary = TokenUsageSummary()
        modelTokenSummaries = [:]
    }

    private func handleProxyOutput(_ chunk: String) {
        proxyStdoutBuffer += chunk
        var logLines: [String] = []

        while let newlineRange = proxyStdoutBuffer.range(of: "\n") {
            let line = String(proxyStdoutBuffer[..<newlineRange.lowerBound])
            proxyStdoutBuffer.removeSubrange(..<newlineRange.upperBound)

            if line.hasPrefix(metricsPrefix) {
                let jsonString = String(line.dropFirst(metricsPrefix.count))
                parseAndRecordTokenMetrics(jsonString)
            } else {
                logLines.append(line + "\n")
            }
        }

        if !proxyStdoutBuffer.isEmpty && !metricsPrefix.hasPrefix(proxyStdoutBuffer) && !proxyStdoutBuffer.hasPrefix(metricsPrefix) {
            logLines.append(proxyStdoutBuffer)
            proxyStdoutBuffer = ""
        }

        if !logLines.isEmpty {
            appendLog(logLines.joined())
        }
    }

    private func flushProxyStdoutBuffer() {
        guard !proxyStdoutBuffer.isEmpty else { return }
        let remainder = proxyStdoutBuffer
        proxyStdoutBuffer = ""
        if remainder.hasPrefix(metricsPrefix) {
            let jsonString = String(remainder.dropFirst(metricsPrefix.count))
            parseAndRecordTokenMetrics(jsonString)
        } else {
            appendLog(remainder)
        }
    }

    private func parseAndRecordTokenMetrics(_ jsonString: String) {
        guard let data = jsonString.data(using: .utf8),
              let metrics = try? JSONDecoder().decode(TokenUsageMetrics.self, from: data)
        else { return }

        let isSuccess = (200..<300).contains(metrics.status)
        if !isSuccess && !metrics.hasUsage {
            return
        }

        lastTokenMetrics = metrics

        if isSuccess && metrics.hasUsage && !(metrics.aborted ?? false) {
            sessionTokenSummary.add(metrics)
            let modelKey = (metrics.model?.isEmpty == false ? metrics.model! : (activeModel ?? "unknown"))
            var summary = modelTokenSummaries[modelKey] ?? TokenUsageSummary()
            summary.add(metrics)
            modelTokenSummaries[modelKey] = summary
        }
    }

    private func appendLog(_ text: String) {
        let filtered = text
            .split(separator: "\n", omittingEmptySubsequences: false)
            .filter { line in
                !(line.contains("\"GET /running HTTP/1.1\"") && line.contains("\"MLXPad/"))
            }
            .joined(separator: "\n")

        guard !filtered.isEmpty else { return }

        let isProxyFormatted = filtered.contains("[PAYLOAD]") || filtered.contains("[RESPONSE]")
        let formatted = isProxyFormatted ? filtered : formatPayloadIfNeeded(filtered)
        logs += formatted
        if logs.count > 40_000 {
            logs = String(logs.suffix(30_000))
        }
    }

    private func formatPayloadIfNeeded(_ chunk: String) -> String {
        let trimmed = chunk.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("{") || trimmed.hasPrefix("[") || trimmed.count > 420 {
            let formatted = PayloadLogFormatter.formatLogBody(chunk, headChars: 180, tailChars: 180)
            return chunk.hasSuffix("\n") ? formatted + "\n" : formatted
        }
        return chunk
    }
}

@MainActor
func makeMenuBarIcon(isRunning: Bool) -> NSImage {
    let size = NSSize(width: 18, height: 18)
    let image = NSImage(size: size, flipped: false) { rect in
        NSColor.black.setStroke()
        NSColor.black.setFill()

        let padRect = rect.insetBy(dx: 2, dy: 2)
        let padPath = NSBezierPath(roundedRect: padRect, xRadius: 4, yRadius: 4)
        padPath.lineWidth = 1.6
        padPath.stroke()

        let coreRect = rect.insetBy(dx: 5.5, dy: 6.2)
        let corePath = NSBezierPath(roundedRect: coreRect, xRadius: 1.5, yRadius: 1.5)
        if isRunning {
            corePath.fill()
        } else {
            corePath.lineWidth = 1.2
            corePath.stroke()
        }
        return true
    }
    image.isTemplate = true
    return image
}

// MARK: - Views

struct DashboardView: View {
    @ObservedObject var store: MLXServerStore
    
    var body: some View {
        let lang = store.config.effectiveLanguage

        VStack(spacing: 12) {
            // 1. 상단 현재 상태 카드 (항상 고정 표시)
            GroupBox {
                HStack(alignment: .top, spacing: 14) {
                    Circle()
                        .fill(store.status.color)
                        .frame(width: 12, height: 12)
                        .padding(.top, 4)
                        .fixedSize()

                    VStack(alignment: .leading, spacing: 6) {
                        // 1행: 모델명 + 상태 배지 + 액션 버튼 우측 정렬
                        HStack(alignment: .center, spacing: 8) {
                            Text(
                                store.activeModel
                                ?? (store.status == .running
                                    ? store.t("메모리 대기 중 (요청 시 자동 로드)", "Idle in Memory (Loads on Request)")
                                    : store.t("로드된 모델 없음", "No Model Loaded"))
                            )
                            .font(.headline)
                            .lineLimit(1)
                            .truncationMode(.middle)

                            Text(store.status.label(lang: lang))
                                .font(.caption)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 2)
                                .background(store.status.color.opacity(0.15))
                                .foregroundStyle(store.status.color)
                                .clipShape(Capsule())
                                .fixedSize()

                            Spacer(minLength: 8)

                            if store.status == .stopped {
                                Button {
                                    store.startDaemon()
                                } label: {
                                    Label(store.t("서버 시작", "Start Server"), systemImage: "play.fill")
                                }
                                .buttonStyle(.borderedProminent)
                                .fixedSize()
                            } else {
                                HStack(spacing: 8) {
                                    Button(store.t("설정 반영 재시작", "Restart")) {
                                        store.startDaemon()
                                    }
                                    .disabled(store.status == .starting || store.status == .stopping)
                                    .fixedSize()

                                    Button(role: .destructive) {
                                        store.stopServer()
                                    } label: {
                                        Label(store.t("서버 종료", "Stop Server"), systemImage: "stop.fill")
                                    }
                                    .buttonStyle(.borderedProminent)
                                    .tint(.red)
                                    .fixedSize()
                                }
                            }
                        }

                        // 2행: Port, TTL, RAM/압축/Swap/압력 배지, PID
                        HStack(spacing: 12) {
                            HStack(spacing: 4) {
                                Text("Port:")
                                TextField("8080", text: Binding(
                                    get: { String(store.config.port) },
                                    set: { store.updatePort($0) }
                                ))
                                .textFieldStyle(.roundedBorder)
                                .frame(width: 58)
                                .disabled(store.status != .stopped)
                                .help(
                                    store.status == .stopped
                                    ? store.t("포트 번호 입력 (1024~65535)", "Enter port number (1024-65535)")
                                    : store.t("서버 실행 중에는 포트를 변경할 수 없습니다", "Cannot change port while server is running")
                                )
                            }
                            .fixedSize(horizontal: true, vertical: false)

                            HStack(spacing: 4) {
                                Text(store.t("TTL(분):", "TTL (min):"))
                                TextField("15", text: Binding(
                                    get: { String(store.config.effectiveTTLMinutes) },
                                    set: { store.updateTTL($0) }
                                ))
                                .textFieldStyle(.roundedBorder)
                                .frame(width: 48)
                                .help(store.t(
                                    "유휴 시 자동 언로드 시간(분). 0이면 자동 언로드 비활성화",
                                    "Auto-unload idle timeout in minutes (0 to disable)"
                                ))
                            }
                            .fixedSize(horizontal: true, vertical: false)

                            Button {
                                store.showMemorySettings.toggle()
                            } label: {
                                Image(systemName: "slider.horizontal.3")
                                    .font(.caption)
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            .help(store.t("메모리 보호 옵션 (Auto / Manual)", "Memory Protection Options (Auto / Manual)"))
                            .popover(isPresented: $store.showMemorySettings, arrowEdge: .bottom) {
                                memorySettingsPopover
                            }

                            HStack(spacing: 8) {
                                Text(String(format: "RAM: %.1f / %.0f GB", store.memoryInfo.usedGB, store.memoryInfo.totalGB))
                                    .foregroundStyle(store.memoryInfo.ramColor)
                                    .fontWeight(store.memoryInfo.ramColor == .secondary ? .regular : .semibold)

                                Text("·")

                                Text(String(format: store.t("압축: %.1f GB", "Compressed: %.1f GB"), store.memoryInfo.compressedGB))
                                    .foregroundStyle(store.memoryInfo.compressedColor)
                                    .fontWeight(store.memoryInfo.compressedColor == .secondary ? .regular : .semibold)

                                Text("·")

                                Text(String(format: "Swap: %.1f GB", store.memoryInfo.swapGB))
                                    .foregroundStyle(store.memoryInfo.swapColor)
                                    .fontWeight(store.memoryInfo.swapColor == .secondary ? .regular : .semibold)

                                Text(store.memoryInfo.pressureLabel(lang: lang))
                                    .font(.caption2.weight(.semibold))
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 1)
                                    .background(store.memoryInfo.pressureColor.opacity(0.15))
                                    .foregroundStyle(store.memoryInfo.pressureColor)
                                    .clipShape(Capsule())
                            }
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .fixedSize(horizontal: true, vertical: false)

                            if let pid = store.serverPID {
                                Text("PID: \(pid)")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                    .fixedSize(horizontal: true, vertical: false)
                            }
                        }

                        // 2.5행: 토큰 사용량 (프록시 :18080 경유 기준)
                        HStack(spacing: 6) {
                            Image(systemName: "chart.bar.xaxis")
                                .font(.caption2)
                                .foregroundStyle(.secondary)

                            if let last = store.lastTokenMetrics {
                                Text(store.t("마지막:", "Last:"))
                                    .foregroundStyle(.secondary)

                                if last.hasUsage {
                                    let inText = last.prompt.map(formatTokenCount) ?? "-"
                                    let outText = last.completion.map(formatTokenCount) ?? "-"
                                    Text("In \(inText)")
                                        .monospacedDigit()
                                    if let cached = last.cached, cached > 0 {
                                        Text("(cache \(formatTokenCount(cached)))")
                                            .foregroundStyle(.teal)
                                            .monospacedDigit()
                                    }
                                    Text("/ Out \(outText)")
                                        .monospacedDigit()
                                } else {
                                    Text("In - / Out -")
                                        .foregroundStyle(.secondary)
                                        .help(store.t(
                                            "응답에 usage 정보가 포함되지 않았습니다. OpenAI 스트리밍은 stream_options.include_usage=true가 필요할 수 있습니다.",
                                            "No usage field in response. OpenAI streaming may require stream_options.include_usage=true."
                                        ))
                                }

                                if let tps = last.tokensPerSecond {
                                    Text(String(format: "· ~%.0f tok/s", tps))
                                        .foregroundStyle(.secondary)
                                        .monospacedDigit()
                                        .help(store.t(
                                            "스트리밍 디코드 속도 (첫 토큰 이후 경과 시간 기준)",
                                            "Streaming decode speed (measured after first token)"
                                        ))
                                } else if last.aborted == true {
                                    Text(store.t("· 중단됨", "· aborted"))
                                        .foregroundStyle(.orange)
                                } else {
                                    Text(String(format: "· %.1fs", last.displayDurationSeconds))
                                        .foregroundStyle(.secondary)
                                        .monospacedDigit()
                                }

                                Text("·")
                                    .foregroundStyle(.tertiary)

                                Button {
                                    store.showTokenDetails.toggle()
                                } label: {
                                    Text(store.t(
                                        "세션: \(formatTokenCount(store.sessionTokenSummary.totalTokens))",
                                        "Session: \(formatTokenCount(store.sessionTokenSummary.totalTokens))"
                                    ))
                                    .monospacedDigit()
                                }
                                .buttonStyle(.plain)
                                .foregroundStyle(.primary)
                                .popover(isPresented: $store.showTokenDetails, arrowEdge: .bottom) {
                                    tokenDetailsPopover
                                }
                                .help(store.t("클릭하여 모델별 세션 토큰 상세 보기", "Click for session & per-model token details"))

                                Button {
                                    store.resetTokenUsage()
                                } label: {
                                    Image(systemName: "arrow.counterclockwise")
                                        .font(.caption2)
                                }
                                .buttonStyle(.borderless)
                                .foregroundStyle(.secondary)
                                .help(store.t("세션 토큰 누적 초기화", "Reset session token usage"))
                            } else {
                                Text(store.t("토큰: :18080 대기 중", "Tokens: Waiting for :18080"))
                                    .foregroundStyle(.secondary)
                                    .help(store.t(
                                        "토큰 사용량과 속도는 로깅 프록시(http://127.0.0.1:18080/v1) 경유 요청만 집계됩니다.",
                                        "Token usage & speed are tracked only for requests routed via the proxy (http://127.0.0.1:18080/v1)."
                                    ))
                            }
                        }
                        .font(.caption)
                        .lineLimit(1)

                        // 3행: Drafter 옵션 행 (설정된 경우에만 표시)
                        if let drafter = store.activeDrafter, !drafter.isEmpty {
                            HStack(spacing: 6) {
                                Text("Drafter:")
                                    .foregroundStyle(.blue)
                                    .fontWeight(.medium)
                                    .fixedSize()

                                Text(drafter)
                                    .foregroundStyle(.blue)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                            }
                            .font(.caption)
                        }
                    }
                }
                .padding(6)
            }

            // 2. My Models 섹션 (접기/펼치기 가능)
            GroupBox {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 8) {
                        Button {
                            store.toggleModelsSection()
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: store.isModelsExpanded ? "chevron.down" : "chevron.right")
                                    .font(.caption.weight(.bold))
                                    .frame(width: 12)
                                Text("My Models")
                                    .font(.subheadline.weight(.semibold))
                                if !store.isModelsExpanded {
                                    Text("(\(store.llmModels.count) LLMs · \(store.drafterModels.count) Drafters)")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)

                        Spacer()

                        if store.isModelsExpanded {
                            Picker(store.t("카테고리", "Category"), selection: $store.selectedFilter) {
                                Text("All (\(store.availableModels.count))").tag("all")
                                Text("LLMs (\(store.llmModels.count))").tag("llm")
                                Text("Drafters (\(store.drafterModels.count))").tag("drafter")
                            }
                            .pickerStyle(.segmented)
                            .frame(width: 250)

                            Button {
                                store.scanModels()
                            } label: {
                                Image(systemName: "arrow.clockwise")
                            }
                            .help(store.t("폴더 다시 스캔", "Rescan folder"))

                            Button(store.t("폴더 변경...", "Change Folder...")) {
                                store.selectModelsDirectory()
                            }
                            .font(.caption)
                        } else {
                            Text(store.config.modelsDirectory)
                                .font(.system(.caption, design: .monospaced))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                    }

                    if store.isModelsExpanded {
                        HStack(spacing: 6) {
                            Image(systemName: "folder.fill")
                                .font(.caption)
                                .foregroundStyle(.blue)
                            Text(store.config.modelsDirectory)
                                .font(.system(.caption, design: .monospaced))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }

                        Divider()

                        if store.availableModels.isEmpty {
                            Text(store.t("지정된 폴더에서 모델 디렉터리를 찾지 못했습니다.", "No model directories found in the selected folder."))
                                .font(.callout)
                                .foregroundStyle(.secondary)
                                .frame(maxWidth: .infinity, alignment: .center)
                                .padding(.vertical, 16)
                        } else {
                            ScrollView {
                                VStack(alignment: .leading, spacing: 12) {
                                    if store.selectedFilter == "all" || store.selectedFilter == "llm" {
                                        VStack(alignment: .leading, spacing: 6) {
                                            HStack(spacing: 6) {
                                                Image(systemName: "cpu")
                                                    .font(.caption)
                                                    .foregroundStyle(.blue)
                                                Text("LLMs")
                                                    .font(.caption.weight(.bold))
                                                    .foregroundStyle(.secondary)
                                            }

                                            if store.llmModels.isEmpty {
                                                Text(store.t("등록된 LLM 모델이 없습니다.", "No LLM models found."))
                                                    .font(.caption)
                                                    .foregroundStyle(.secondary)
                                                    .padding(.leading, 8)
                                            } else {
                                                ForEach(store.llmModels, id: \.self) { model in
                                                    llmRow(for: model)
                                                }
                                            }
                                        }
                                    }

                                    if store.selectedFilter == "all" || store.selectedFilter == "drafter" {
                                        VStack(alignment: .leading, spacing: 6) {
                                            HStack(spacing: 6) {
                                                Image(systemName: "bolt.horizontal.fill")
                                                    .font(.caption)
                                                    .foregroundStyle(.purple)
                                                Text("Drafters")
                                                    .font(.caption.weight(.bold))
                                                    .foregroundStyle(.secondary)
                                            }

                                            if store.drafterModels.isEmpty {
                                                Text(store.t("등록된 Drafter 모델이 없습니다.", "No Drafter models found."))
                                                    .font(.caption)
                                                    .foregroundStyle(.secondary)
                                                    .padding(.leading, 8)
                                            } else {
                                                ForEach(store.drafterModels, id: \.self) { model in
                                                    drafterRow(for: model)
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                            .frame(maxHeight: store.isLogsExpanded ? 210 : 420)
                        }
                    }
                }
                .padding(6)
            }

            // 2.5 Custom CLI 모델 섹션
            GroupBox {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        Image(systemName: "terminal")
                            .font(.caption)
                            .foregroundStyle(.orange)
                        Text("Custom CLI")
                            .font(.subheadline.weight(.semibold))
                        Text("(\(store.activeCustomModels.count))")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Spacer()
                        Button("+ muse-inference") {
                            store.addMuseInferencePreset()
                        }
                        .font(.caption)
                        Button(store.t("+ 직접 추가", "+ Add Custom")) {
                            store.addEmptyCustomModel()
                        }
                        .font(.caption)
                    }

                    if let customs = store.config.customModels, !customs.isEmpty {
                        ForEach(customs) { entry in
                            let cleanName = entry.name.trimmingCharacters(in: .whitespacesAndNewlines)
                            let cleanCmd = entry.cmd.trimmingCharacters(in: .whitespacesAndNewlines)
                            let isCurrent = (store.activeModel == cleanName && store.status == .running)
                            HStack(spacing: 8) {
                                Toggle("", isOn: Binding(
                                    get: { entry.isEnabled },
                                    set: { store.updateCustomModel(id: entry.id, isEnabled: $0) }
                                ))
                                .toggleStyle(.checkbox)
                                .labelsHidden()

                                TextField("model_id", text: Binding(
                                    get: { entry.name },
                                    set: { store.updateCustomModel(id: entry.id, name: $0) }
                                ))
                                .textFieldStyle(.roundedBorder)
                                .font(.system(.caption, design: .monospaced))
                                .frame(width: 130)

                                TextField("cmd (--port ${PORT})", text: Binding(
                                    get: { entry.cmd },
                                    set: { store.updateCustomModel(id: entry.id, cmd: $0) }
                                ))
                                .textFieldStyle(.roundedBorder)
                                .font(.system(.caption, design: .monospaced))

                                if isCurrent {
                                    Text(store.t("로드됨", "Loaded"))
                                        .font(.caption.weight(.semibold))
                                        .foregroundStyle(.green)
                                        .frame(width: 56)
                                } else {
                                    Button(store.activeModel == nil ? store.t("로드", "Load") : store.t("전환", "Swap")) {
                                        store.loadModel(cleanName)
                                    }
                                    .buttonStyle(.borderedProminent)
                                    .controlSize(.small)
                                    .disabled(!entry.isEnabled || cleanName.isEmpty || cleanCmd.isEmpty || store.status == .starting || store.status == .stopping || store.isSwappingModel)
                                    .frame(width: 56)
                                }

                                Button(role: .destructive) {
                                    store.removeCustomModel(id: entry.id)
                                } label: {
                                    Image(systemName: "trash")
                                        .font(.caption)
                                }
                                .buttonStyle(.borderless)
                                .help(store.t("삭제", "Remove"))
                            }
                        }
                        if customs.contains(where: { $0.isEnabled && !$0.cmd.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !$0.cmd.contains("${PORT}") }) {
                            Text(store.t(
                                "⚠️ 명령어에 ${PORT}가 없습니다. 고정 포트(예: 8080) 대신 --port ${PORT}를 사용하세요.",
                                "⚠️ Missing ${PORT} in command. Use --port ${PORT} instead of a fixed port."
                            ))
                            .font(.caption2)
                            .foregroundStyle(.orange)
                        }
                        Text(store.t("추가·수정·토글 후 '설정 반영 재시작'을 누르면 config.yaml에 반영됩니다.", "Click 'Restart' to apply changes to config.yaml."))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    } else {
                        Text(store.t("외부 CLI 엔진(예: muse-inference)을 등록할 수 있습니다.", "Register external CLI engines (e.g., muse-inference)."))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(6)
            }

            // 3. 실시간 서버 로그 뷰어
            GroupBox {
                VStack(spacing: 6) {
                    HStack(spacing: 8) {
                        Button {
                            store.toggleLogsSection()
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: store.isLogsExpanded ? "chevron.down" : "chevron.right")
                                    .font(.caption.weight(.bold))
                                    .frame(width: 12)
                                Text(store.t("실시간 서버 로그", "Live Server Logs"))
                                    .font(.subheadline.weight(.semibold))
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)

                        Spacer()

                        if store.isLogsExpanded {
                            Toggle(store.t("자동 스크롤", "Auto-scroll"), isOn: $store.autoScroll)
                                .toggleStyle(.checkbox)
                                .font(.caption)

                            Button(store.t("로그 복사", "Copy Logs")) {
                                NSPasteboard.general.clearContents()
                                NSPasteboard.general.setString(store.logs, forType: .string)
                            }
                            .font(.caption)

                            Button(store.t("지우기", "Clear")) {
                                store.clearLogs()
                            }
                            .font(.caption)
                        } else if let lastLine = store.logs.split(separator: "\n").last {
                            Text(String(lastLine))
                                .font(.system(.caption, design: .monospaced))
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .truncationMode(.tail)
                        }
                    }

                    if store.isLogsExpanded {
                        ScrollViewReader { proxy in
                            ScrollView {
                                Text(store.logs.isEmpty ? store.t("대기 중...", "Waiting...") : store.logs)
                                    .font(.system(size: 11.5, design: .monospaced))
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .lineLimit(nil)
                                    .fixedSize(horizontal: false, vertical: true)
                                    .textSelection(.enabled)
                                    .padding(8)
                                    .id("LOG_BOTTOM")
                            }
                            .frame(minHeight: 160, maxHeight: .infinity)
                            .background(Color(nsColor: .textBackgroundColor))
                            .clipShape(RoundedRectangle(cornerRadius: 6))
                            .overlay(
                                RoundedRectangle(cornerRadius: 6)
                                    .stroke(Color.secondary.opacity(0.2), lineWidth: 1)
                            )
                            .onChange(of: store.logs) { _, _ in
                                if store.autoScroll {
                                    withAnimation(.easeOut(duration: 0.15)) {
                                        proxy.scrollTo("LOG_BOTTOM", anchor: .bottom)
                                    }
                                }
                            }
                        }
                    }
                }
                .padding(6)
            }

            if !store.isModelsExpanded && !store.isLogsExpanded {
                Spacer(minLength: 0)
            }
        }
        .padding(16)
        .frame(minWidth: 780, minHeight: 420)
    }

    @ViewBuilder
    private var tokenDetailsPopover: some View {
        let session = store.sessionTokenSummary
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(store.t("세션 토큰 사용량", "Session Token Usage"))
                    .font(.headline)
                Spacer()
                Button(store.t("초기화", "Reset")) {
                    store.resetTokenUsage()
                }
                .controlSize(.small)
            }

            if let last = store.lastTokenMetrics {
                VStack(alignment: .leading, spacing: 2) {
                    Text(store.t("마지막 요청", "Last Request"))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    HStack(spacing: 8) {
                        if let model = last.model, !model.isEmpty {
                            Text(model)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                        if let ttft = last.ttft_ms {
                            Text(String(format: "TTFT %.2fs", ttft / 1000.0))
                                .foregroundStyle(.secondary)
                                .monospacedDigit()
                        }
                        Text(String(format: "%.2fs", last.displayDurationSeconds))
                            .foregroundStyle(.secondary)
                            .monospacedDigit()
                    }
                    .font(.caption2)
                }
            }

            Grid(alignment: .leading, horizontalSpacing: 14, verticalSpacing: 4) {
                GridRow {
                    Text(store.t("총합", "Total"))
                        .foregroundStyle(.secondary)
                    Text("\(formatTokenCount(session.totalTokens)) (\(session.totalTokens.formatted()))")
                        .monospacedDigit()
                        .fontWeight(.semibold)
                }
                GridRow {
                    Text(store.t("입력 (In)", "Prompt (In)"))
                        .foregroundStyle(.secondary)
                    Text(session.totalPrompt.formatted())
                        .monospacedDigit()
                }
                GridRow {
                    Text(store.t("출력 (Out)", "Completion (Out)"))
                        .foregroundStyle(.secondary)
                    Text(session.totalCompletion.formatted())
                        .monospacedDigit()
                }
                if session.totalCached > 0 {
                    GridRow {
                        Text(store.t("캐시 히트", "Cached"))
                            .foregroundStyle(.teal)
                        Text(session.totalCached.formatted())
                            .foregroundStyle(.teal)
                            .monospacedDigit()
                    }
                }
                GridRow {
                    Text(store.t("집계 요청", "Requests"))
                        .foregroundStyle(.secondary)
                    Text("\(session.requestCount)")
                        .monospacedDigit()
                }
            }
            .font(.caption)

            if !store.modelTokenSummaries.isEmpty {
                Divider()
                VStack(alignment: .leading, spacing: 4) {
                    Text(store.t("모델별 누적", "By Model"))
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    ForEach(store.modelTokenSummaries.sorted(by: { $0.value.totalTokens > $1.value.totalTokens }), id: \.key) { model, summary in
                        HStack {
                            Text(model)
                                .lineLimit(1)
                                .truncationMode(.middle)
                            Spacer()
                            Text("In \(formatTokenCount(summary.totalPrompt)) / Out \(formatTokenCount(summary.totalCompletion))")
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                        .font(.caption2)
                    }
                }
            }

            Text(store.t(":18080 프록시 경유 요청만 집계됩니다.", "Tracks requests routed through the :18080 proxy only."))
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .padding(14)
        .frame(width: 310)
    }

    @ViewBuilder
    private var memorySettingsPopover: some View {
        let mode = store.config.effectiveMemoryProtectionMode
        VStack(alignment: .leading, spacing: 10) {
            Text(store.t("메모리 보호 옵션", "Memory Protection"))
                .font(.headline)

            Picker(store.t("모드", "Mode"), selection: Binding(
                get: { mode },
                set: { store.setMemoryProtectionMode($0) }
            )) {
                Text(store.t("자동 추천 (Auto)", "Auto")).tag(MemoryProtectionMode.auto)
                Text(store.t("수동 설정 (Manual)", "Manual")).tag(MemoryProtectionMode.manual)
            }
            .pickerStyle(.segmented)

            if mode == .auto {
                let totalGB = Int(store.memoryInfo.totalGB.rounded())
                VStack(alignment: .leading, spacing: 4) {
                    Text(store.t("총 RAM \(totalGB)GB 대비 모델 용량 비율로 자동 적용됩니다:", "Auto-applied by model size / \(totalGB)GB RAM ratio:"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text("• < 35%: cache 4, prefill default, KV Off")
                    Text("• 35–55%: cache 2, prefill 512, KV Off")
                    Text("• ≥ 55%: cache 1, prefill 512, KV 8-bit*")
                    Text(store.t("* Drafter 연결 mlx_vlm 모델은 KV 양자화 자동 제외", "* KV quantization skipped on mlx_vlm + Drafter"))
                        .foregroundStyle(.secondary)
                }
                .font(.caption2)
            } else {
                Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 8) {
                    GridRow {
                        Text("KV Cache:")
                            .font(.caption)
                        Picker("", selection: Binding(
                            get: { store.config.kvBits ?? 0 },
                            set: { store.setKVBits($0 == 0 ? nil : $0) }
                        )) {
                            Text("Off (FP16)").tag(0)
                            Text("8-bit").tag(8)
                            Text("4-bit").tag(4)
                        }
                        .labelsHidden()
                        .frame(width: 130)
                    }
                    GridRow {
                        Text("Prompt Cache (mlx_lm):")
                            .font(.caption)
                        Picker("", selection: Binding(
                            get: { store.config.promptCacheSize ?? 0 },
                            set: { store.setPromptCacheSize($0 == 0 ? nil : $0) }
                        )) {
                            Text("Default (10)").tag(0)
                            Text("1").tag(1)
                            Text("2").tag(2)
                            Text("4").tag(4)
                        }
                        .labelsHidden()
                        .frame(width: 130)
                    }
                    GridRow {
                        Text("Prefill Step:")
                            .font(.caption)
                        Picker("", selection: Binding(
                            get: { store.config.prefillStepSize ?? 0 },
                            set: { store.setPrefillStepSize($0 == 0 ? nil : $0) }
                        )) {
                            Text("Default").tag(0)
                            Text("512").tag(512)
                            Text("1024").tag(1024)
                            Text("2048").tag(2048)
                        }
                        .labelsHidden()
                        .frame(width: 130)
                    }
                }
            }

            Text(store.t("변경 후 '설정 반영 재시작'을 누르면 적용됩니다.", "Click 'Restart' to apply changes."))
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .padding(14)
        .frame(width: 320)
    }

    @ViewBuilder
    private func llmRow(for model: String) -> some View {
        let isCurrent = (store.activeModel == model && store.status == .running)
        let selectedDrafter = store.config.drafterMap[model] ?? ""
        let resolved = store.effectiveBackend(for: model)
        let pref = store.backendPreference(for: model)
        let isVLMModel = store.modelMetadata[model]?.hasVision == true
        let isUsingVLM = resolved.backend == .mlxVLM
        let modelSizeGB = store.modelMetadata[model]?.sizeGB ?? 0

        HStack(spacing: 10) {
            Image(systemName: isCurrent ? "checkmark.circle.fill" : "cube.box")
                .foregroundStyle(isCurrent ? .green : .blue)

            Text(model)
                .font(.system(.body, design: .monospaced))
                .fontWeight(isCurrent ? .semibold : .regular)
                .lineLimit(1)

            Button {
                store.setRole(for: model, to: .drafter)
            } label: {
                Text("LLM")
                    .font(.caption2.weight(.semibold))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color.blue.opacity(0.12))
                    .foregroundStyle(.blue)
                    .clipShape(RoundedRectangle(cornerRadius: 4))
            }
            .buttonStyle(.plain)
            .help(store.t("클릭하여 Drafter로 분류 변경", "Click to switch role to Drafter"))

            if isVLMModel {
                Text("VLM")
                    .font(.caption2.weight(.medium))
                    .padding(.horizontal, 5)
                    .padding(.vertical, 2)
                    .background(Color.teal.opacity(0.12))
                    .foregroundStyle(.teal)
                    .clipShape(RoundedRectangle(cornerRadius: 4))
                    .help(store.t("비전(Vision) 입력을 지원하는 모델입니다. mlx_vlm 백엔드에서 이미지·Anthropic·Responses API를 활용할 수 있습니다.", "Vision-capable model. Select mlx_vlm for full vision, Anthropic, and Responses API support."))
            }

            if modelSizeGB > 0 {
                Text(String(format: "%.1f GB", modelSizeGB))
                    .font(.caption2.monospacedDigit())
                    .padding(.horizontal, 5)
                    .padding(.vertical, 2)
                    .background(Color.secondary.opacity(0.10))
                    .foregroundStyle(.secondary)
                    .clipShape(RoundedRectangle(cornerRadius: 4))
            }

            if resolved.isLockedToVLM {
                HStack(spacing: 3) {
                    Image(systemName: "lock.fill")
                        .font(.system(size: 8))
                    Text("mlx_vlm")
                }
                .font(.caption2)
                .padding(.horizontal, 5)
                .padding(.vertical, 2)
                .background(Color.purple.opacity(0.14))
                .foregroundStyle(.purple)
                .clipShape(RoundedRectangle(cornerRadius: 4))
                .help(store.t(
                    "mlx_lm은 \(resolved.lockReason ?? "MTP/Assistant") Drafter를 지원하지 않아 mlx_vlm으로 고정됩니다.",
                    "Locked to mlx_vlm because mlx_lm does not support \(resolved.lockReason ?? "MTP/Assistant") drafters."
                ))
            } else {
                Menu {
                    Button {
                        store.setBackend(for: model, to: .auto)
                    } label: {
                        if pref == .auto {
                            Label(store.t("자동 (Auto)", "Auto"), systemImage: "checkmark")
                        } else {
                            Text(store.t("자동 (Auto)", "Auto"))
                        }
                    }
                    Button {
                        store.setBackend(for: model, to: .mlxLM)
                    } label: {
                        if pref == .mlxLM {
                            Label("mlx_lm", systemImage: "checkmark")
                        } else {
                            Text("mlx_lm")
                        }
                    }
                    Button {
                        store.setBackend(for: model, to: .mlxVLM)
                    } label: {
                        if pref == .mlxVLM {
                            Label("mlx_vlm", systemImage: "checkmark")
                        } else {
                            Text("mlx_vlm")
                        }
                    }
                } label: {
                    HStack(spacing: 3) {
                        Text(isUsingVLM ? "mlx_vlm" : "mlx_lm")
                        Image(systemName: "chevron.down")
                            .font(.system(size: 7, weight: .semibold))
                    }
                    .font(.caption2)
                    .padding(.horizontal, 5)
                    .padding(.vertical, 2)
                    .background((isUsingVLM ? Color.purple : Color.secondary).opacity(0.12))
                    .foregroundStyle(isUsingVLM ? Color.purple : Color.secondary)
                    .clipShape(RoundedRectangle(cornerRadius: 4))
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
                .help(store.t(
                    "백엔드 선택 (현재: \(pref == .auto ? "자동 → " : "")\(resolved.backend.label)). 변경 후 재시작 시 적용됩니다.",
                    "Select backend (current: \(pref == .auto ? "Auto → " : "")\(resolved.backend.label)). Restart server to apply."
                ))
            }

            Spacer()

            Picker("Drafter", selection: Binding(
                get: { selectedDrafter },
                set: { store.setDrafter(for: model, drafter: $0) }
            )) {
                Text(store.t("Drafter 없음", "No Drafter")).tag("")
                ForEach(store.drafterModels, id: \.self) { candidate in
                    Text(candidate).tag(candidate)
                }
            }
            .labelsHidden()
            .frame(width: 220)

            if isCurrent {
                Text(store.t("로드됨", "Loaded"))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.green)
                    .frame(width: 64)
            } else {
                Button(store.activeModel == nil ? store.t("로드", "Load") : store.t("전환", "Swap")) {
                    store.loadModel(model)
                }
                .buttonStyle(.borderedProminent)
                .disabled(store.status == .starting || store.status == .stopping || store.isSwappingModel)
                .frame(width: 64)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(isCurrent ? Color.green.opacity(0.08) : Color.secondary.opacity(0.05))
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }

    @ViewBuilder
    private func drafterRow(for model: String) -> some View {
        let linkedLLMs = store.config.drafterMap.filter { $0.value == model }.map { $0.key }.sorted()

        HStack(spacing: 10) {
            Image(systemName: "bolt.circle")
                .foregroundStyle(.purple)

            Text(model)
                .font(.system(.body, design: .monospaced))
                .lineLimit(1)

            Button {
                store.setRole(for: model, to: .llm)
            } label: {
                Text("Drafter")
                    .font(.caption2.weight(.semibold))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color.purple.opacity(0.14))
                    .foregroundStyle(.purple)
                    .clipShape(RoundedRectangle(cornerRadius: 4))
            }
            .buttonStyle(.plain)
            .help(store.t("클릭하여 LLM으로 분류 변경", "Click to switch role to LLM"))

            Spacer()

            if linkedLLMs.isEmpty {
                Text(store.t("연결된 LLM 없음", "No linked LLMs"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                Text(store.t("연결됨: \(linkedLLMs.joined(separator: ", "))", "Linked: \(linkedLLMs.joined(separator: ", "))"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(Color.purple.opacity(0.04))
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }
}

struct MenuBarContentView: View {
    @ObservedObject var store: MLXServerStore
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        let lang = store.config.effectiveLanguage

        Button(store.t("MLXPad 열기", "Open MLXPad")) {
            openWindow(id: "dashboard")
            NSApp.activate(ignoringOtherApps: true)
        }

        Divider()

        if store.status == .stopped {
            Text(store.t("llama-swap: 중지됨", "llama-swap: Not Running"))
            Text(store.t("로드된 모델 없음", "No Models Loaded"))
        } else {
            Text("llama-swap: \(store.status.label(lang: lang)) (:\(String(store.config.port)))")
            if let model = store.activeModel {
                Text(store.t("로드됨: \(model)", "Loaded: \(model)"))
            } else {
                Text(store.t("대기 중 (전환 가능)", "Idle (Ready to Swap)"))
            }
            if let drafter = store.activeDrafter {
                Text("Drafter: \(drafter)")
            }
        }

        if store.sessionTokenSummary.requestCount > 0 {
            let totalStr = formatTokenCount(store.sessionTokenSummary.totalTokens)
            if let tps = store.lastTokenMetrics?.tokensPerSecond {
                Text(store.t(
                    "토큰: \(totalStr) (최근 ~\(Int(tps.rounded())) tok/s)",
                    "Tokens: \(totalStr) (last ~\(Int(tps.rounded())) tok/s)"
                ))
            } else {
                Text(store.t("토큰: \(totalStr)", "Tokens: \(totalStr)"))
            }
        }

        Divider()

        if store.status == .stopped {
            Button(store.t("서버 시작", "Start Server")) {
                store.startDaemon()
            }
        } else {
            Button(store.t("서버 종료", "Stop Server")) {
                store.stopServer()
            }
        }

        Menu(store.t("모델 로드", "Load Model")) {
            let customList = store.activeCustomModels
            if store.llmModels.isEmpty && customList.isEmpty {
                Text(store.t("LLM 모델 없음", "No LLM Models Found"))
            } else {
                ForEach(store.llmModels, id: \.self) { model in
                    let isRunning = (store.activeModel == model && store.status == .running)
                    let drafter = store.config.drafterMap[model]
                    let suffix = drafter != nil ? store.t(" (+ Drafter)", " (+ Drafter)") : ""
                    let title = "\(model)\(suffix)"

                    Button {
                        store.loadModel(model)
                    } label: {
                        if isRunning {
                            Label(title, systemImage: "checkmark")
                        } else {
                            Text(title)
                        }
                    }
                }
                if !store.llmModels.isEmpty && !customList.isEmpty {
                    Divider()
                }
                ForEach(customList) { entry in
                    let model = entry.name.trimmingCharacters(in: .whitespacesAndNewlines)
                    let isRunning = (store.activeModel == model && store.status == .running)
                    let title = "\(model) (CLI)"

                    Button {
                        store.loadModel(model)
                    } label: {
                        if isRunning {
                            Label(title, systemImage: "checkmark")
                        } else {
                            Text(title)
                        }
                    }
                }
            }
        }

        Divider()

        Button(store.t("MLXPad 종료", "Quit MLXPad")) {
            Task {
                await store.stopServerSync()
                NSApplication.shared.terminate(nil)
            }
        }
        .keyboardShortcut("q", modifiers: .command)
    }
}

// MARK: - App Entry & Lifecycle

final class AppDelegate: NSObject, NSApplicationDelegate {
    var store: MLXServerStore?

    func applicationDidFinishLaunching(_ notification: Notification) {
        if let iconURL = Bundle.main.url(forResource: "AppIcon", withExtension: "icns"),
           let image = NSImage(contentsOf: iconURL) {
            NSApplication.shared.applicationIconImage = image
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        guard let store else { return }
        terminateSwapProcesses(on: store.config.port)
    }
}

@main
struct MLXPadApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    @StateObject private var store = MLXServerStore()

    var body: some Scene {
        Window("MLXPad", id: "dashboard") {
            DashboardView(store: store)
                .onAppear {
                    appDelegate.store = store
                }
        }
        .defaultSize(width: 800, height: 640)

        MenuBarExtra {
            MenuBarContentView(store: store)
        } label: {
            HStack(spacing: 4) {
                Image(nsImage: makeMenuBarIcon(isRunning: store.status == .running))
                if let model = store.activeModel, store.status == .running {
                    Text(model.replacingOccurrences(of: "gemma-4-", with: ""))
                }
            }
        }
        .menuBarExtraStyle(.menu)
    }
}
