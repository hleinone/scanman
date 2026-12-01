/// `array[safe: i]`: the element at `i`, or nil when `i` is out of range.
extension Array {
    subscript(safe index: Int) -> Element? { indices.contains(index) ? self[index] : nil }
}
