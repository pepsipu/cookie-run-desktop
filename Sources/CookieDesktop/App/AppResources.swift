import Foundation

enum AppResources {
    static func url(_ path: String) -> URL {
        let packaged = Bundle.main.resourceURL!.appending(path: path)
        if FileManager.default.fileExists(atPath: packaged.path) {
            return packaged
        }
        return Bundle.module.url(forResource: path, withExtension: nil)!
    }
}
