enum RecorderError: Error {
    case noInputDevice
    case engineStartFailed(String)
}
