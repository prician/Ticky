import XCTest
import TickyCore
import TickyPhoneAudio

@MainActor
final class iPhoneAudioPlaybackServiceTests: XCTestCase {
    func testiPhone音频占位拒绝所有播放操作且不产生播放() {
        let service = iPhoneAudioPlaybackService()

        XCTAssertThrowsError(try service.start(bpm: BPM(180)!)) { error in
            XCTAssertEqual(error as? iPhoneAudioUnavailableError, .notImplemented)
        }
        XCTAssertThrowsError(try service.pause()) { error in
            XCTAssertEqual(error as? iPhoneAudioUnavailableError, .notImplemented)
        }
        XCTAssertThrowsError(try service.resume()) { error in
            XCTAssertEqual(error as? iPhoneAudioUnavailableError, .notImplemented)
        }
        XCTAssertThrowsError(try service.stop()) { error in
            XCTAssertEqual(error as? iPhoneAudioUnavailableError, .notImplemented)
        }
    }
}
