import Foundation

/// GitHubのリリースに置く version.json の中身
public struct UpdateInfo: Codable, Equatable {
    public var version: String
    public var build: Int
    public var notes: String?

    public init(version: String, build: Int, notes: String? = nil) {
        self.version = version
        self.build = build
        self.notes = notes
    }
}

/// どのリリース（公開版 latest／試作版 beta）から来た情報か
public struct UpdateCandidate: Equatable {
    public var info: UpdateInfo
    public var tag: String

    public init(info: UpdateInfo, tag: String) {
        self.info = info
        self.tag = tag
    }
}

public enum UpdateChooser {
    /// 今の版より新しいもののうち、いちばん新しいものを選ぶ
    public static func best(current: Int, candidates: [UpdateCandidate]) -> UpdateCandidate? {
        candidates
            .filter { $0.info.build > current }
            .max { $0.info.build < $1.info.build }
    }
}
