/// Passes of every Anime4K shader file, in the order the original runs them.
/// `MAIN` is the picture itself; the kernels live in `Anime4K.metal`.
enum Anime4KFile: CaseIterable, Sendable {
    case clampStatistics, clampApply, deblur
    case restoreM, restoreS, upscaleM, upscaleS, upscaleDenoiseM, upscaleDenoiseS

    struct Stage: Equatable, Sendable {
        let function: String
        let inputs: [String]
        let output: String
        let sizedAs: String
        let scale: Int
        let components: Int

        init(_ function: String, inputs: [String], output: String, sizedAs: String, scale: Int = 1, components: Int = 4) {
            self.function = function
            self.inputs = inputs
            self.output = output
            self.sizedAs = sizedAs
            self.scale = scale
            self.components = components
        }
    }

    var stages: [Stage] {
        switch self {
        case .clampStatistics:
            return [
                Stage("anime4k_clamp_max_x", inputs: ["MAIN"], output: "STATSMAX", sizedAs: "MAIN", components: 1),
                Stage("anime4k_clamp_max_y", inputs: ["STATSMAX"], output: "STATSMAX", sizedAs: "MAIN", components: 1),
            ]
        case .clampApply:
            return [
                Stage("anime4k_clamp_apply", inputs: ["MAIN", "STATSMAX"], output: "MAIN", sizedAs: "MAIN"),
            ]
        case .deblur:
            return [
                Stage("anime4k_deblur_luma", inputs: ["MAIN"], output: "LINELUMA", sizedAs: "MAIN", components: 1),
                Stage("anime4k_deblur_x", inputs: ["LINELUMA"], output: "MMKERNEL", sizedAs: "MAIN"),
                Stage("anime4k_deblur_y", inputs: ["MMKERNEL"], output: "MMKERNEL", sizedAs: "MAIN"),
                Stage("anime4k_deblur_apply", inputs: ["MAIN", "LINELUMA", "MMKERNEL"], output: "MAIN", sizedAs: "MAIN"),
            ]
        case .restoreM:
            return [
                Stage("anime4k_restore_m_0", inputs: ["MAIN"], output: "conv2d_tf", sizedAs: "MAIN"),
                Stage("anime4k_restore_m_1", inputs: ["conv2d_tf"], output: "conv2d_1_tf", sizedAs: "conv2d_tf"),
                Stage("anime4k_restore_m_2", inputs: ["conv2d_1_tf"], output: "conv2d_2_tf", sizedAs: "conv2d_1_tf"),
                Stage("anime4k_restore_m_3", inputs: ["conv2d_2_tf"], output: "conv2d_3_tf", sizedAs: "conv2d_2_tf"),
                Stage("anime4k_restore_m_4", inputs: ["conv2d_3_tf"], output: "conv2d_4_tf", sizedAs: "conv2d_3_tf"),
                Stage("anime4k_restore_m_5", inputs: ["conv2d_4_tf"], output: "conv2d_5_tf", sizedAs: "conv2d_4_tf"),
                Stage("anime4k_restore_m_6", inputs: ["conv2d_5_tf"], output: "conv2d_6_tf", sizedAs: "conv2d_5_tf"),
                Stage("anime4k_restore_m_7", inputs: ["MAIN", "conv2d_tf", "conv2d_1_tf", "conv2d_2_tf", "conv2d_3_tf", "conv2d_4_tf", "conv2d_5_tf", "conv2d_6_tf"], output: "MAIN", sizedAs: "conv2d_tf"),
            ]
        case .restoreS:
            return [
                Stage("anime4k_restore_s_0", inputs: ["MAIN"], output: "conv2d_tf", sizedAs: "MAIN"),
                Stage("anime4k_restore_s_1", inputs: ["conv2d_tf"], output: "conv2d_1_tf", sizedAs: "conv2d_tf"),
                Stage("anime4k_restore_s_2", inputs: ["conv2d_1_tf"], output: "conv2d_2_tf", sizedAs: "conv2d_1_tf"),
                Stage("anime4k_restore_s_3", inputs: ["MAIN", "conv2d_2_tf"], output: "MAIN", sizedAs: "conv2d_2_tf"),
            ]
        case .upscaleM:
            return [
                Stage("anime4k_upscale_m_0", inputs: ["MAIN"], output: "conv2d_tf", sizedAs: "MAIN"),
                Stage("anime4k_upscale_m_1", inputs: ["conv2d_tf"], output: "conv2d_1_tf", sizedAs: "conv2d_tf"),
                Stage("anime4k_upscale_m_2", inputs: ["conv2d_1_tf"], output: "conv2d_2_tf", sizedAs: "conv2d_1_tf"),
                Stage("anime4k_upscale_m_3", inputs: ["conv2d_2_tf"], output: "conv2d_3_tf", sizedAs: "conv2d_2_tf"),
                Stage("anime4k_upscale_m_4", inputs: ["conv2d_3_tf"], output: "conv2d_4_tf", sizedAs: "conv2d_3_tf"),
                Stage("anime4k_upscale_m_5", inputs: ["conv2d_4_tf"], output: "conv2d_5_tf", sizedAs: "conv2d_4_tf"),
                Stage("anime4k_upscale_m_6", inputs: ["conv2d_5_tf"], output: "conv2d_6_tf", sizedAs: "conv2d_5_tf"),
                Stage("anime4k_upscale_m_7", inputs: ["conv2d_tf", "conv2d_1_tf", "conv2d_2_tf", "conv2d_3_tf", "conv2d_4_tf", "conv2d_5_tf", "conv2d_6_tf"], output: "conv2d_last_tf", sizedAs: "conv2d_tf"),
                Stage("anime4k_upscale_m_8", inputs: ["MAIN", "conv2d_last_tf"], output: "MAIN", sizedAs: "conv2d_last_tf", scale: 2),
            ]
        case .upscaleS:
            return [
                Stage("anime4k_upscale_s_0", inputs: ["MAIN"], output: "conv2d_tf", sizedAs: "MAIN"),
                Stage("anime4k_upscale_s_1", inputs: ["conv2d_tf"], output: "conv2d_1_tf", sizedAs: "conv2d_tf"),
                Stage("anime4k_upscale_s_2", inputs: ["conv2d_1_tf"], output: "conv2d_2_tf", sizedAs: "conv2d_1_tf"),
                Stage("anime4k_upscale_s_3", inputs: ["conv2d_2_tf"], output: "conv2d_last_tf", sizedAs: "conv2d_2_tf"),
                Stage("anime4k_upscale_s_4", inputs: ["MAIN", "conv2d_last_tf"], output: "MAIN", sizedAs: "conv2d_last_tf", scale: 2),
            ]
        case .upscaleDenoiseM:
            return [
                Stage("anime4k_denoise_m_0", inputs: ["MAIN"], output: "conv2d_tf", sizedAs: "MAIN"),
                Stage("anime4k_denoise_m_1", inputs: ["conv2d_tf"], output: "conv2d_1_tf", sizedAs: "conv2d_tf"),
                Stage("anime4k_denoise_m_2", inputs: ["conv2d_1_tf"], output: "conv2d_2_tf", sizedAs: "conv2d_1_tf"),
                Stage("anime4k_denoise_m_3", inputs: ["conv2d_2_tf"], output: "conv2d_3_tf", sizedAs: "conv2d_2_tf"),
                Stage("anime4k_denoise_m_4", inputs: ["conv2d_3_tf"], output: "conv2d_4_tf", sizedAs: "conv2d_3_tf"),
                Stage("anime4k_denoise_m_5", inputs: ["conv2d_4_tf"], output: "conv2d_5_tf", sizedAs: "conv2d_4_tf"),
                Stage("anime4k_denoise_m_6", inputs: ["conv2d_5_tf"], output: "conv2d_6_tf", sizedAs: "conv2d_5_tf"),
                Stage("anime4k_denoise_m_7", inputs: ["conv2d_tf", "conv2d_1_tf", "conv2d_2_tf", "conv2d_3_tf", "conv2d_4_tf", "conv2d_5_tf", "conv2d_6_tf"], output: "conv2d_last_tf", sizedAs: "conv2d_tf"),
                Stage("anime4k_denoise_m_8", inputs: ["MAIN", "conv2d_last_tf"], output: "MAIN", sizedAs: "conv2d_last_tf", scale: 2),
            ]
        case .upscaleDenoiseS:
            return [
                Stage("anime4k_denoise_s_0", inputs: ["MAIN"], output: "conv2d_tf", sizedAs: "MAIN"),
                Stage("anime4k_denoise_s_1", inputs: ["conv2d_tf"], output: "conv2d_1_tf", sizedAs: "conv2d_tf"),
                Stage("anime4k_denoise_s_2", inputs: ["conv2d_1_tf"], output: "conv2d_2_tf", sizedAs: "conv2d_1_tf"),
                Stage("anime4k_denoise_s_3", inputs: ["conv2d_2_tf"], output: "conv2d_last_tf", sizedAs: "conv2d_2_tf"),
                Stage("anime4k_denoise_s_4", inputs: ["MAIN", "conv2d_last_tf"], output: "MAIN", sizedAs: "conv2d_last_tf", scale: 2),
            ]
        }
    }
}
