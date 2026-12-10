import Foundation
import Darwin

@main
struct TestMain {
    static func main() {
        exit(SelfTestRunner.run() ? 0 : 1)
    }
}
