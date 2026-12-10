import Foundation
import Darwin

@main
struct TestMain {
    static func main() {
        exit(Int32(SelfTest.run()))
    }
}
