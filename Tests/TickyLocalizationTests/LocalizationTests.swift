import Foundation
import XCTest
@testable import TickyLocalization

final class LocalizationTests: XCTestCase {
    func testCommonCatalogProvidesEnglishAndSimplifiedChinese() throws {
        let english = try localizedBundle("en")
        let simplifiedChinese = try localizedBundle("zh-Hans")

        XCTAssertEqual(
            english.localizedString(forKey: "workout.pause", value: nil, table: nil),
            "Pause"
        )
        XCTAssertEqual(
            simplifiedChinese.localizedString(forKey: "workout.pause", value: nil, table: nil),
            "暂停"
        )
        XCTAssertEqual(
            english.localizedString(forKey: "metric.unit.kilometers", value: nil, table: nil),
            "km"
        )
        XCTAssertEqual(
            simplifiedChinese.localizedString(forKey: "metric.unit.kilometers", value: nil, table: nil),
            "公里"
        )
        XCTAssertEqual(
            simplifiedChinese.localizedString(forKey: "health.write_failure", value: nil, table: nil),
            "无法写入健康数据"
        )
        XCTAssertEqual(
            english.localizedString(forKey: "health.watch_launch_failure", value: nil, table: nil),
            "Couldn’t open Ticky on Apple Watch. This workout will continue."
        )
        XCTAssertEqual(
            simplifiedChinese.localizedString(forKey: "health.watch_launch_failure", value: nil, table: nil),
            "未能在 Apple Watch 上打开，本次运动继续"
        )
        XCTAssertEqual(
            simplifiedChinese.localizedString(forKey: "workout.status_playing", value: nil, table: nil),
            "运动中"
        )
        XCTAssertEqual(
            simplifiedChinese.localizedString(forKey: "workout.status_paused", value: nil, table: nil),
            "已暂停"
        )
        XCTAssertEqual(
            simplifiedChinese.localizedString(forKey: "workout.elapsed", value: nil, table: nil),
            "已用时"
        )
    }

    func testCommonCatalogProvidesTraditionalChineseJapaneseAndKorean() throws {
        let traditionalChinese = try localizedBundle("zh-Hant")
        let japanese = try localizedBundle("ja")
        let korean = try localizedBundle("ko")

        XCTAssertEqual(
            traditionalChinese.localizedString(forKey: "workout.pause", value: nil, table: nil),
            "暫停"
        )
        XCTAssertEqual(
            japanese.localizedString(forKey: "workout.pause", value: nil, table: nil),
            "一時停止"
        )
        XCTAssertEqual(
            korean.localizedString(forKey: "workout.pause", value: nil, table: nil),
            "일시정지"
        )
        XCTAssertEqual(
            traditionalChinese.localizedString(forKey: "stage.training_title", value: nil, table: nil),
            "階段步頻訓練"
        )
        XCTAssertEqual(
            japanese.localizedString(forKey: "stage.training_title", value: nil, table: nil),
            "ステージケイデンス"
        )
        XCTAssertEqual(
            korean.localizedString(forKey: "stage.training_title", value: nil, table: nil),
            "단계별 케이던스"
        )
    }

    func testUnsupportedLocalePrefersDevelopmentLanguage() {
        XCTAssertEqual(
            Bundle.preferredLocalizations(
                from: ["en", "ja", "ko", "zh-Hans", "zh-Hant"],
                forPreferences: ["fr"]
            ).first,
            "en"
        )
    }

    func testSupportedLocaleResolvesToItsOwnLocalization() {
        XCTAssertEqual(
            Bundle.preferredLocalizations(
                from: ["en", "ja", "ko", "zh-Hans", "zh-Hant"],
                forPreferences: ["ja-JP"]
            ).first,
            "ja"
        )
        XCTAssertEqual(
            Bundle.preferredLocalizations(
                from: ["en", "ja", "ko", "zh-Hans", "zh-Hant"],
                forPreferences: ["ko-KR"]
            ).first,
            "ko"
        )
        XCTAssertEqual(
            Bundle.preferredLocalizations(
                from: ["en", "ja", "ko", "zh-Hans", "zh-Hant"],
                forPreferences: ["zh-Hant-TW"]
            ).first,
            "zh-Hant"
        )
    }

    func testFormatNormalizesIntArgumentsForLongLongPlaceholders() {
        let normalized = TickyLocalization.normalizedFormatArguments([10, 170])

        XCTAssertTrue(normalized[0] is Int64)
        XCTAssertTrue(normalized[1] is Int64)
        XCTAssertEqual(
            TickyLocalization.format(
                "%lld min · %lld spm",
                locale: Locale(identifier: "en_US_POSIX"),
                arguments: [10, 170]
            ),
            "10 min · 170 spm"
        )
    }

    private func localizedBundle(_ language: String) throws -> Bundle {
        let path = try XCTUnwrap(
            TickyLocalization.bundle.path(forResource: language, ofType: "lproj")
        )
        return try XCTUnwrap(Bundle(path: path))
    }
}
