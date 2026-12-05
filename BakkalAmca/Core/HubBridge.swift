import Foundation
import MLXLMCommon
import HuggingFace
import Tokenizers

/// Hugging Face'ten model indirme ve tokenizer yükleme köprüsü (anahtarsız, herkese açık modeller).
enum HubBridge {
    struct DownloadError: LocalizedError {
        let id: String
        var errorDescription: String? { "Geçersiz model adı: \(id)" }
    }

    struct Downloader: MLXLMCommon.Downloader {
        let hub = HubClient()

        func download(id: String,
                      revision: String?,
                      matching patterns: [String],
                      useLatest: Bool,
                      progressHandler: @Sendable @escaping (Foundation.Progress) -> Void) async throws -> URL {
            guard let repoID = HuggingFace.Repo.ID(rawValue: id) else { throw DownloadError(id: id) }
            return try await hub.downloadSnapshot(of: repoID,
                                                  revision: revision ?? "main",
                                                  matching: patterns,
                                                  progressHandler: { @MainActor progress in progressHandler(progress) })
        }
    }

    struct TokenizerBridge: MLXLMCommon.Tokenizer {
        let upstream: any Tokenizers.Tokenizer

        func encode(text: String, addSpecialTokens: Bool) -> [Int] {
            upstream.encode(text: text, addSpecialTokens: addSpecialTokens)
        }
        func decode(tokenIds: [Int], skipSpecialTokens: Bool) -> String {
            upstream.decode(tokens: tokenIds, skipSpecialTokens: skipSpecialTokens)
        }
        func convertTokenToId(_ token: String) -> Int? { upstream.convertTokenToId(token) }
        func convertIdToToken(_ id: Int) -> String? { upstream.convertIdToToken(id) }
        var bosToken: String? { upstream.bosToken }
        var eosToken: String? { upstream.eosToken }
        var unknownToken: String? { upstream.unknownToken }

        func applyChatTemplate(messages: [[String: any Sendable]],
                               tools: [[String: any Sendable]]?,
                               additionalContext: [String: any Sendable]?) throws -> [Int] {
            do {
                return try upstream.applyChatTemplate(messages: messages, tools: tools, additionalContext: additionalContext)
            } catch Tokenizers.TokenizerError.missingChatTemplate {
                throw MLXLMCommon.TokenizerError.missingChatTemplate
            }
        }
    }

    struct TokenizerLoader: MLXLMCommon.TokenizerLoader {
        func load(from directory: URL) async throws -> any MLXLMCommon.Tokenizer {
            TokenizerBridge(upstream: try await Tokenizers.AutoTokenizer.from(modelFolder: directory))
        }
    }

    static func loadContainer(_ configuration: ModelConfiguration,
                              progress: @escaping @Sendable (Double) -> Void) async throws -> ModelContainer {
        try await loadModelContainer(from: Downloader(),
                                     using: TokenizerLoader(),
                                     configuration: configuration,
                                     progress: .download { p in progress(p.fractionCompleted) })
    }
}
