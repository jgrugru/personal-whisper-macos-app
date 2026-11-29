protocol Recording: AnyObject {
    func start() throws          // throws RecorderError
    func stop() -> [Float]       // 16 kHz mono; never throws
    func snapshot() -> [Float]   // copy of the samples so far, keeps recording
}
