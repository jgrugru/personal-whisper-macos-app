@MainActor protocol Inserting {
    func insert(_ text: String) async    // returns after clipboard restore
    func copyOnly(_ text: String)
}
