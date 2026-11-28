extension Collection where Element: Comparable {
    /// The middle value once sorted (the upper one of the two middles for an even count),
    /// or nil when empty.
    var median: Element? {
        isEmpty ? nil : sorted()[count / 2]
    }
}
