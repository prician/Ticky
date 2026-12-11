import XCTest
import TickyCore
import TickyPhoneAudio

@MainActor
final class iPhoneAudioPlaybackServiceTests: XCTestCase {
    #if !os(iOS)
    func testiPhone音频服务在非iOS测试宿主不伪装播放() {
        let service = iPhoneAudioPlaybackService()

        XCTAssertThrowsError(try service.start(bpm: BPM(180)!)) { error in
            XCTAssertEqual(
                error as? iPhoneAudioUnavailableError,
                .unsupportedPlatform
            )
        }
    }
    #endif
}
