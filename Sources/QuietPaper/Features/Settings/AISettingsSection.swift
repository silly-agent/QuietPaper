import SwiftUI

/// 设置面板中的 AI 配置区块：API Key、模型与本地向量索引。
struct AISettingsSection: View {
    @EnvironmentObject private var model: AppModel
    @State private var apiKey: String = ""
    @State private var selectedService = AIService.selected
    @State private var selectedModel = AIService.selected.storedModel
    @State private var isSaving = false
    @State private var saveError: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 6) {
                Text("AI 服务")
                    .font(AppTypography.rowTitleStrong)
                Picker("AI 服务", selection: $selectedService) {
                    ForEach(AIService.allCases) { service in
                        Text(service.name).tag(service)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .controlSize(.small)

                Text("笔记问答和数据库助手使用同一服务。发送的问题及相关上下文由 \(selectedService.host) 处理。")
                    .font(AppTypography.tertiary)
                    .foregroundStyle(.tertiary)
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("\(selectedService.name) API Key")
                    .font(AppTypography.rowTitleStrong)
                SecureField("输入 API Key", text: $apiKey)
                    .textFieldStyle(.roundedBorder)
                    .controlSize(.small)
                    .onChange(of: apiKey) { _ in saveError = nil }
                Text(selectedService == .grok ? "从 Grok API 控制台获取 API Key。密钥保存在 macOS 钥匙串。" : "从 DeepSeek 开放平台获取 API Key。密钥保存在本机应用中。")
                    .font(AppTypography.tertiary)
                    .foregroundStyle(.tertiary)
                if usesEnvironmentKey {
                    Text("当前进程中的 \(selectedService.environmentKey) 优先。")
                        .font(AppTypography.tertiary)
                        .foregroundStyle(.tertiary)
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                Text("模型")
                    .font(AppTypography.rowTitleStrong)
                Picker("模型", selection: $selectedModel) {
                    ForEach(selectedService.models, id: \.self) { model in
                        Text(selectedService.modelName(model)).tag(model)
                    }
                }
                .pickerStyle(.radioGroup)
                .labelsHidden()
                .controlSize(.small)
            }

            HStack {
                if model.isRebuildingIndex {
                    ProgressView()
                        .controlSize(.small)
                        .scaleEffect(0.7)
                    Text("正在重建索引…")
                        .font(AppTypography.secondary)
                } else {
                    Text("已索引 \(model.vectorChunkCount) 个文本片段")
                        .font(AppTypography.secondary)
                }
                Spacer()
                Button("重建索引") {
                    model.rebuildVectorIndex()
                }
                .controlSize(.small)
                .disabled(model.isRebuildingIndex)
                .pointingHandCursor()
            }
            .padding(12)
            .background(Theme.control, in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(Color.primary.opacity(0.06), lineWidth: 0.5))

            Text("仅使用系统内置 NLP 模型将普通笔记内容向量化；API 请求、数据库连接及标记为 AI 不可读的项目或模块不进入向量索引。向量化和检索过程完全离线，不发送数据到网络。")
                .font(AppTypography.tertiary)
                .foregroundStyle(.tertiary)
                .lineSpacing(2)
                .fixedSize(horizontal: false, vertical: true)

            if let saveError {
                Text(saveError)
                    .font(AppTypography.secondary)
                    .foregroundColor(.red)
            }

            HStack {
                Spacer()
                Button(action: save) {
                    if isSaving {
                        ProgressView().controlSize(.small)
                    } else {
                        Text("保存")
                    }
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
                .disabled((apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !usesEnvironmentKey) || isSaving)
                .pointingHandCursor()
            }
        }
        .onAppear(perform: loadServiceSettings)
        .onChange(of: selectedService) { _ in loadServiceSettings() }
    }

    private var usesEnvironmentKey: Bool {
        selectedService.environmentAPIKey?.isEmpty == false
    }

    private func loadServiceSettings() {
        selectedModel = selectedService.storedModel
        saveError = nil
        if ProcessInfo.processInfo.arguments.contains("--in-memory-preview") {
            apiKey = ""
        } else {
            apiKey = KeychainStore(service: selectedService).get() ?? ""
        }
    }

    private func save() {
        let key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty || usesEnvironmentKey else { return }

        isSaving = true
        saveError = nil

        do {
            if !key.isEmpty { try KeychainStore(service: selectedService).set(value: key) }
            UserDefaults.standard.set(selectedModel, forKey: selectedService.modelKey)
            UserDefaults.standard.set(selectedService.rawValue, forKey: AIService.selectionKey)
            model.refreshAIProvider()
        } catch {
            saveError = "保存失败：\(error.localizedDescription)"
        }
        isSaving = false
    }
}
