import XCTest
@testable import AnixCore

final class PlayerEnhancementTests: XCTestCase {
    private let iPhone = VideoSize(width: 1179, height: 2556)
    private let iPad = VideoSize(width: 2048, height: 2732)

    private func size(_ width: Int, _ height: Int) -> VideoSize { VideoSize(width: width, height: height) }

    func testOutputSizeFollowsScreen() {
        XCTAssertEqual(EnhancementPlan.outputSize(source: size(854, 480), display: iPhone), size(1708, 960))
        XCTAssertEqual(EnhancementPlan.outputSize(source: size(1280, 720), display: iPhone), size(2096, 1179))
        XCTAssertEqual(EnhancementPlan.outputSize(source: size(1920, 1080), display: iPhone), size(1920, 1080))
        XCTAssertEqual(EnhancementPlan.outputSize(source: size(1920, 1080), display: iPad), size(2732, 1537))
    }

    private let sharpening = ["anime4k_deblur_luma", "anime4k_deblur_x", "anime4k_deblur_y", "anime4k_deblur_apply"]

    func testChains() throws {
        let sd = try XCTUnwrap(EnhancementPlan(tier: .medium, source: size(854, 480), display: iPhone))
        XCTAssertEqual(sd.passes.map(\.function), ["anime4k_clamp_max_x", "anime4k_clamp_max_y"]
            + (0...8).map { "anime4k_denoise_m_\($0)" } + ["anime4k_clamp_apply"] + sharpening)

        let hd = try XCTUnwrap(EnhancementPlan(tier: .small, source: size(1280, 720), display: iPhone))
        XCTAssertEqual(hd.passes.map(\.function), ["anime4k_clamp_max_x", "anime4k_clamp_max_y"]
            + (0...3).map { "anime4k_restore_s_\($0)" } + (0...4).map { "anime4k_upscale_s_\($0)" }
            + ["anime4k_downscale", "anime4k_clamp_apply"] + sharpening)

        let fullHD = try XCTUnwrap(EnhancementPlan(tier: .medium, source: size(1920, 1080), display: iPhone))
        XCTAssertEqual(fullHD.passes.count, 2 + 8 + 1 + 4)

        let lite = try XCTUnwrap(EnhancementPlan(tier: .lite, source: size(1280, 720), display: iPhone))
        XCTAssertEqual(lite.passes.map(\.function), ["anime4k_downscale"] + sharpening)
        XCTAssertEqual(lite.outputSize, size(2096, 1179))

        XCTAssertNil(EnhancementPlan(tier: .lite, source: size(2560, 1440), display: iPad))
        XCTAssertNotNil(EnhancementPlan(tier: .lite, source: size(1920, 1088), display: iPad))
        XCTAssertNil(EnhancementPlan(tier: .lite, source: size(0, 0), display: iPad))
    }

    /// Replays every plan and checks that each pass reads exactly the data its shader expects.
    func testTexturesAreNeverOverwrittenBeforeUse() throws {
        let stagesByFunction = Dictionary(
            uniqueKeysWithValues: (Anime4KFile.allCases.flatMap(\.stages) + [EnhancementPlan.resampleStage])
                .map { ($0.function, $0) }
        )
        for tier in EnhancementTier.allCases {
            for source in [size(640, 360), size(854, 480), size(1280, 720), size(1920, 1080)] {
                for display in [iPhone, iPad] {
                    let plan = try XCTUnwrap(EnhancementPlan(tier: tier, source: source, display: display))
                    var content: [Int: String] = [0: "MAIN"]
                    for pass in plan.passes {
                        let stage = try XCTUnwrap(stagesByFunction[pass.function])
                        XCTAssertFalse(pass.inputs.contains(pass.output))
                        XCTAssertNotEqual(pass.output, 0)
                        XCTAssertEqual(pass.inputs.map { content[$0] }, stage.inputs)
                        XCTAssertEqual(plan.textures[pass.output - 1].components, stage.components)
                        for (texture, name) in content where name == stage.output { content[texture] = nil }
                        content[pass.output] = stage.output
                    }
                    XCTAssertEqual(content[plan.result], "MAIN")
                    XCTAssertEqual(plan.textures[plan.result - 1].size, plan.outputSize)
                    XCTAssertLessThanOrEqual(plan.textures.count, 16)
                }
            }
        }
    }

    private func feed(_ governor: inout EnhancementGovernor, cost: TimeInterval) -> Bool {
        for _ in 0..<(EnhancementGovernor.warmUpFrames + EnhancementGovernor.watchFrames) where governor.record(cost, budget: 0.017) {
            return true
        }
        return false
    }

    func testBudgetFollowsFrameRate() {
        XCTAssertEqual(EnhancementGovernor.budget(frameDuration: 1.0 / 24, rate: 1), 0.025, accuracy: 0.0001)
        XCTAssertEqual(EnhancementGovernor.budget(frameDuration: 1.0 / 24, rate: 1.5), 0.0167, accuracy: 0.0001)
        XCTAssertEqual(EnhancementGovernor.budget(frameDuration: 1.0 / 60, rate: 1), 0.010, accuracy: 0.0001)
        XCTAssertEqual(EnhancementGovernor.budget(frameDuration: 1.0 / 24, rate: 0.5), 0.025, accuracy: 0.0001)
    }

    func testGovernorKeepsFastTier() {
        var governor = EnhancementGovernor()
        XCTAssertFalse(feed(&governor, cost: 0.008))
        XCTAssertEqual(governor.tier, .medium)
    }

    func testGovernorStepsDownAndGivesUp() {
        var governor = EnhancementGovernor()
        XCTAssertTrue(feed(&governor, cost: 0.030))
        XCTAssertEqual(governor.tier, .small)
        XCTAssertTrue(feed(&governor, cost: 0.030))
        XCTAssertEqual(governor.tier, .lite)
        XCTAssertTrue(feed(&governor, cost: 0.030))
        XCTAssertNil(governor.tier)
        XCTAssertFalse(governor.record(0.030, budget: 0.017))
    }

    func testGovernorSkipsMiddleTierWhenHopeless() {
        var governor = EnhancementGovernor()
        XCTAssertTrue(feed(&governor, cost: 0.080))
        XCTAssertEqual(governor.tier, .lite)
    }

    func testCoolDownStopsAtLite() {
        var governor = EnhancementGovernor()
        XCTAssertTrue(governor.coolDown())
        XCTAssertTrue(governor.coolDown())
        XCTAssertFalse(governor.coolDown())
        XCTAssertEqual(governor.tier, .lite)
    }
}
