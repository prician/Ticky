public protocol BPMStorage {
    func loadBPM() -> Int?
    func saveBPM(_ bpm: BPM)
}
