// Anime4K by bloc97, https://github.com/bloc97/Anime4K (commit 7684e95), ported from GLSL to Metal.
// The CNN kernels at the bottom are generated from the original weights: do not edit them by hand.
//
// MIT License
//
// Copyright (c) 2019 bloc97
//
// Permission is hereby granted, free of charge, to any person obtaining a copy
// of this software and associated documentation files (the "Software"), to deal
// in the Software without restriction, including without limitation the rights
// to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
// copies of the Software, and to permit persons to whom the Software is
// furnished to do so, subject to the following conditions:
//
// The above copyright notice and this permission notice shall be included in all
// copies or substantial portions of the Software.
//
// THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
// IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
// FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
// AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
// LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
// OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
// SOFTWARE.

#include <metal_stdlib>
using namespace metal;

constexpr sampler linearClamp(coord::normalized, address::clamp_to_edge, filter::linear);

static inline float2 textureSize(texture2d<half, access::sample> texture) {
    return float2(float(texture.get_width()), float(texture.get_height()));
}

/// Normalized centre of the output pixel.
static inline float2 pixelCenter(texture2d<half, access::write> texture, uint2 gid) {
    return (float2(gid) + 0.5f) / float2(float(texture.get_width()), float(texture.get_height()));
}

static inline half luma(half4 color) {
    return dot(half3(0.299h, 0.587h, 0.114h), color.rgb);
}

// MARK: - Output

struct QuadVertex {
    float4 position [[position]];
    float2 uv;
};

vertex QuadVertex enhancedVideoVertex(uint id [[vertex_id]]) {
    const float2 uv = float2(float((id << 1) & 2), float(id & 2));
    QuadVertex out;
    out.position = float4(uv.x * 2.0f - 1.0f, 1.0f - uv.y * 2.0f, 0.0f, 1.0f);
    out.uv = uv;
    return out;
}

fragment half4 enhancedVideoFragment(QuadVertex in [[stage_in]], texture2d<half, access::sample> image [[texture(0)]]) {
    return half4(image.sample(linearClamp, in.uv).rgb, 1.0h);
}

/// Anime4K-v4.0-AutoDownscalePre-x2: a linear resample to the output size.
kernel void anime4k_downscale(
    texture2d<half, access::sample> mainTex [[texture(0)]],
    texture2d<half, access::write> outTex [[texture(1)]],
    uint2 gid [[thread_position_in_grid]]
) {
    outTex.write(mainTex.sample(linearClamp, pixelCenter(outTex, gid)), gid);
}

// MARK: - Clamp Highlights

static inline half lumaMax5(texture2d<half, access::sample> texture, float2 pos, float2 d, bool isColor) {
    half result = 0.0h;
    for (int i = -2; i <= 2; i++) {
        const half4 value = texture.sample(linearClamp, pos + d * float(i));
        result = max(result, isColor ? luma(value) : value.x);
    }
    return result;
}

kernel void anime4k_clamp_max_x(
    texture2d<half, access::sample> mainTex [[texture(0)]],
    texture2d<half, access::write> outTex [[texture(1)]],
    uint2 gid [[thread_position_in_grid]]
) {
    const float2 d = float2(1.0f / textureSize(mainTex).x, 0.0f);
    outTex.write(half4(lumaMax5(mainTex, pixelCenter(outTex, gid), d, true), 0.0h, 0.0h, 0.0h), gid);
}

kernel void anime4k_clamp_max_y(
    texture2d<half, access::sample> statsTex [[texture(0)]],
    texture2d<half, access::write> outTex [[texture(1)]],
    uint2 gid [[thread_position_in_grid]]
) {
    const float2 d = float2(0.0f, 1.0f / textureSize(statsTex).y);
    outTex.write(half4(lumaMax5(statsTex, pixelCenter(outTex, gid), d, false), 0.0h, 0.0h, 0.0h), gid);
}

kernel void anime4k_clamp_apply(
    texture2d<half, access::sample> mainTex [[texture(0)]],
    texture2d<half, access::sample> statsTex [[texture(1)]],
    texture2d<half, access::write> outTex [[texture(2)]],
    uint2 gid [[thread_position_in_grid]]
) {
    const float2 pos = pixelCenter(outTex, gid);
    const half4 color = mainTex.sample(linearClamp, pos);
    const half current = luma(color);
    const half limited = min(current, statsTex.sample(linearClamp, pos).x);
    outTex.write(color - half4(current - limited), gid);
}

// MARK: - Deblur DoG

static inline half gaussian7(half a, half b, half c, half d, half e) {
    return (a + e) * 0.06136h + (b + d) * 0.24477h + c * 0.38774h;
}

kernel void anime4k_deblur_luma(
    texture2d<half, access::sample> mainTex [[texture(0)]],
    texture2d<half, access::write> outTex [[texture(1)]],
    uint2 gid [[thread_position_in_grid]]
) {
    outTex.write(half4(luma(mainTex.sample(linearClamp, pixelCenter(outTex, gid))), 0.0h, 0.0h, 0.0h), gid);
}

kernel void anime4k_deblur_x(
    texture2d<half, access::sample> lumaTex [[texture(0)]],
    texture2d<half, access::write> outTex [[texture(1)]],
    uint2 gid [[thread_position_in_grid]]
) {
    const float2 pos = pixelCenter(outTex, gid);
    const float2 d = float2(1.0f / textureSize(lumaTex).x, 0.0f);
    const half a = lumaTex.sample(linearClamp, pos - d * 2.0f).x;
    const half b = lumaTex.sample(linearClamp, pos - d).x;
    const half c = lumaTex.sample(linearClamp, pos).x;
    const half e = lumaTex.sample(linearClamp, pos + d).x;
    const half f = lumaTex.sample(linearClamp, pos + d * 2.0f).x;
    outTex.write(half4(gaussian7(a, b, c, e, f), min(min(b, c), e), max(max(b, c), e), 0.0h), gid);
}

kernel void anime4k_deblur_y(
    texture2d<half, access::sample> kernelTex [[texture(0)]],
    texture2d<half, access::write> outTex [[texture(1)]],
    uint2 gid [[thread_position_in_grid]]
) {
    const float2 pos = pixelCenter(outTex, gid);
    const float2 d = float2(0.0f, 1.0f / textureSize(kernelTex).y);
    const half4 a = kernelTex.sample(linearClamp, pos - d * 2.0f);
    const half4 b = kernelTex.sample(linearClamp, pos - d);
    const half4 c = kernelTex.sample(linearClamp, pos);
    const half4 e = kernelTex.sample(linearClamp, pos + d);
    const half4 f = kernelTex.sample(linearClamp, pos + d * 2.0f);
    outTex.write(half4(gaussian7(a.x, b.x, c.x, e.x, f.x), min(min(b.y, c.y), e.y), max(max(b.z, c.z), e.z), 0.0h), gid);
}

kernel void anime4k_deblur_apply(
    texture2d<half, access::sample> mainTex [[texture(0)]],
    texture2d<half, access::sample> lumaTex [[texture(1)]],
    texture2d<half, access::sample> kernelTex [[texture(2)]],
    texture2d<half, access::write> outTex [[texture(3)]],
    uint2 gid [[thread_position_in_grid]]
) {
    const half strength = 0.6h;
    const half curve = 0.6h;
    const half threshold = 0.1h;
    const half noise = 0.001h;

    const float2 pos = pixelCenter(outTex, gid);
    const half4 color = mainTex.sample(linearClamp, pos);
    const half line = lumaTex.sample(linearClamp, pos).x;
    const half4 stats = kernelTex.sample(linearClamp, pos);

    const half difference = (line - stats.x) * strength;
    const half range = threshold - noise;
    half amount = abs(difference);
    if (amount > noise) {
        amount = pow((amount - noise) / range, curve) * range + noise;
        amount = difference < 0.0h ? -amount : amount;
    } else {
        amount = difference;
    }
    const half sharpened = min(max(amount + line, stats.y), stats.z) - line;
    outTex.write(color + half4(sharpened), gid);
}

// MARK: - CNN

// Anime4K-v4.0-Restore-CNN-Soft-(M)-Conv-4x3x3x3
kernel void anime4k_restore_m_0(
    texture2d<half, access::sample> mainTex [[texture(0)]],
    texture2d<half, access::write> outTex [[texture(1)]],
    uint2 gid [[thread_position_in_grid]]
) {
    const float2 pos = pixelCenter(outTex, gid);
    const float2 d = 1.0f / textureSize(mainTex);
    const half4 s0 = mainTex.sample(linearClamp, pos + d * float2(-1.0f, -1.0f));
    const half4 s1 = mainTex.sample(linearClamp, pos + d * float2(-1.0f, 0.0f));
    const half4 s2 = mainTex.sample(linearClamp, pos + d * float2(-1.0f, 1.0f));
    const half4 s3 = mainTex.sample(linearClamp, pos + d * float2(0.0f, -1.0f));
    const half4 s4 = mainTex.sample(linearClamp, pos);
    const half4 s5 = mainTex.sample(linearClamp, pos + d * float2(0.0f, 1.0f));
    const half4 s6 = mainTex.sample(linearClamp, pos + d * float2(1.0f, -1.0f));
    const half4 s7 = mainTex.sample(linearClamp, pos + d * float2(1.0f, 0.0f));
    const half4 s8 = mainTex.sample(linearClamp, pos + d * float2(1.0f, 1.0f));
    half4 result = half4x4(-0.073079124h, 0.11507942h, 0.028201895h, -0.021776304h, -0.25251916h, -0.08662003h, 0.38814726h, 0.4146095h, 0.06326891h, 0.01635252h, 0.06423356h, 0.13488062h, 0.0h, 0.0h, 0.0h, 0.0h) * s0;
    result += half4x4(-0.059791833h, -0.03105604h, 0.041643705h, 0.35197195h, -0.17314838h, 0.067622855h, -0.032012507h, 0.09691628h, -0.11094062h, 0.007625051h, 0.094762206h, -0.05824145h, 0.0h, 0.0h, 0.0h, 0.0h) * s1;
    result += half4x4(-0.120281175h, 0.027440755h, -0.026316144h, -0.025291128h, -0.41698205h, -0.05966847h, -0.28400028h, -0.06946398h, -0.10906026h, -0.015854035h, -0.028724853h, -0.06626416h, 0.0h, 0.0h, 0.0h, 0.0h) * s2;
    result += half4x4(0.068752654h, -0.12652585h, 0.38200122h, 0.17978846h, 0.2749825h, 0.015504972h, 0.21765926h, 0.2246602h, -0.062151223h, 0.07457783h, 0.13588274h, -0.037328478h, 0.0h, 0.0h, 0.0h, 0.0h) * s3;
    result += half4x4(0.3718559h, 0.025637252h, -0.4048626h, -0.41484925h, 0.24768798h, 0.09984098h, -0.5663632h, -0.6659978h, 0.212067h, -0.08328392h, -0.5277322h, -0.016879432h, 0.0h, 0.0h, 0.0h, 0.0h) * s4;
    result += half4x4(-0.11072714h, -0.010321538h, 0.11265787h, 0.0055236337h, -0.13345073h, 0.004847663h, 0.3744461h, -0.4038564h, -0.09893075h, 0.031325124h, 0.2883957h, -0.04268903h, 0.0h, 0.0h, 0.0h, 0.0h) * s5;
    result += half4x4(0.10444391h, -0.60588187h, 0.02543334h, 0.10911738h, -0.10860678h, 0.15701362h, 0.29235297h, 0.045803998h, 0.076250754h, -0.10799697h, 0.08841044h, 0.08145623h, 0.0h, 0.0h, 0.0h, 0.0h) * s6;
    result += half4x4(-0.04246739h, -0.1225759h, 0.11280305h, -0.12079673h, 0.5289142h, -0.011892906h, -0.0800465h, 0.05915611h, -0.126204h, 0.08239301h, -0.0092391195h, -0.07672885h, 0.0h, 0.0h, 0.0h, 0.0h) * s7;
    result += half4x4(-0.11922264h, 0.14036109h, -0.09491126h, 0.05112697h, -0.12543046h, -0.08662423h, -0.041537095h, 0.048038274h, 0.11672854h, -0.006516173h, -0.023524825h, 0.030505095h, 0.0h, 0.0h, 0.0h, 0.0h) * s8;
    result += half4(-0.07697861h, 0.41154122h, 0.042374082h, -0.087270625h);
    outTex.write(result, gid);
}

// Anime4K-v4.0-Restore-CNN-Soft-(M)-Conv-4x3x3x8
kernel void anime4k_restore_m_1(
    texture2d<half, access::sample> conv [[texture(0)]],
    texture2d<half, access::write> outTex [[texture(1)]],
    uint2 gid [[thread_position_in_grid]]
) {
    const float2 pos = pixelCenter(outTex, gid);
    const float2 d = 1.0f / textureSize(conv);
    const half4 s0 = conv.sample(linearClamp, pos + d * float2(-1.0f, -1.0f));
    const half4 s1 = conv.sample(linearClamp, pos + d * float2(-1.0f, 0.0f));
    const half4 s2 = conv.sample(linearClamp, pos + d * float2(-1.0f, 1.0f));
    const half4 s3 = conv.sample(linearClamp, pos + d * float2(0.0f, -1.0f));
    const half4 s4 = conv.sample(linearClamp, pos);
    const half4 s5 = conv.sample(linearClamp, pos + d * float2(0.0f, 1.0f));
    const half4 s6 = conv.sample(linearClamp, pos + d * float2(1.0f, -1.0f));
    const half4 s7 = conv.sample(linearClamp, pos + d * float2(1.0f, 0.0f));
    const half4 s8 = conv.sample(linearClamp, pos + d * float2(1.0f, 1.0f));
    half4 result = half4x4(-0.09419103h, -0.1178418h, 0.09523275h, 0.24648252h, 0.03595256h, -0.05417468h, -0.029167585h, -0.012279932h, 0.08852021h, -0.12534834h, 0.0604663h, 0.050634373h, -0.19536541h, 0.21548285h, 0.040379744h, -0.28046605h) * max(s0, half4(0.0h));
    result += half4x4(-0.13783203h, 0.17191975h, 0.06956328h, 0.005270252h, -0.029844455h, -0.17657366h, 0.03439078h, 0.048861686h, 0.12017991h, -0.087307535h, 0.11815637h, 0.31309614h, 0.08440897h, 0.09969244h, -0.06220224h, 0.2633136h) * max(s1, half4(0.0h));
    result += half4x4(0.098606475h, -0.05856224h, -0.01163882h, -0.020945825h, -0.08988821h, 0.18520717h, 0.011407763h, 0.20973705h, 0.21017794h, 0.038311377h, -0.018910313h, 0.053878684h, -0.08751144h, -0.0081623215h, 0.29060364h, 0.14363094h) * max(s2, half4(0.0h));
    result += half4x4(0.13354321h, -0.38046083h, 0.14157647h, 0.10190452h, -0.045502663h, 0.0053245644h, -0.10817685h, -0.048371315h, 0.16157807h, 0.2086147h, 0.07632662h, 0.24636099h, -0.0053555835h, -0.19587666h, -0.46687222h, 0.002362032h) * max(s3, half4(0.0h));
    result += half4x4(0.28275147h, -0.1468291h, 0.24075283h, -0.35119128h, 0.18727398h, 0.3833064h, 0.08667899h, 0.15021381h, -0.092296466h, -0.25686404h, -0.116076745h, 0.2231862h, -0.27637103h, 0.12317917h, -0.0341737h, -0.40077657h) * max(s4, half4(0.0h));
    result += half4x4(-0.007041629h, 0.18089123h, -0.21195571h, -0.12346183h, -0.06088577h, -0.30784377h, 0.0048495876h, 0.06013008h, 0.07200418h, -0.0076884073h, 0.02632822h, -0.0011575016h, 0.21025613h, -0.2573419h, -0.06994815h, 0.32497165h) * max(s5, half4(0.0h));
    result += half4x4(0.0016823286h, -0.014366541h, -0.5049525h, 0.048534572h, -0.0057915323h, -0.0030526456h, -0.028976317h, -0.16376147h, -0.15560333h, -0.053708192h, -0.055678204h, -0.13087665h, 0.0048869387h, 0.027514834h, 0.017380254h, -0.06743363h) * max(s6, half4(0.0h));
    result += half4x4(0.044514824h, -0.1754644h, -0.26664957h, 0.1486667h, 0.114894986h, 0.061640915h, -0.13305616h, 0.06450565h, 0.03552732h, 0.2835473h, 0.13800526h, 0.005875215h, 0.15751484h, 0.41759813h, -0.19406971h, 0.071032055h) * max(s7, half4(0.0h));
    result += half4x4(-0.18419577h, -0.05527526h, 0.017057603h, -0.1146602h, 0.15775396h, -0.01188916h, 0.09368113h, 0.05765405h, 0.064170234h, -0.017833546h, 0.12100514h, -0.06250493h, 0.2421206h, 0.15719843h, 0.23718071h, 0.023142194h) * max(s8, half4(0.0h));
    result += half4x4(0.079226464h, 0.07877355h, -0.022315226h, -0.13507473h, 0.14683898h, 0.028739132h, -0.24479519h, -0.280197h, -0.13223173h, 0.21732429h, -0.1546993h, 0.045442928h, 0.163642h, -0.07062695h, 0.03805918h, 0.060860883h) * max(-s0, half4(0.0h));
    result += half4x4(0.095216066h, -0.16650215h, -0.34863555h, -0.025274571h, 0.3064775h, -0.034196265h, -0.25773287h, 0.19570488h, -0.005434017h, 0.26308087h, 0.009404902h, -0.24736062h, 0.05558232h, -0.014217521h, 0.03667355h, -0.15134114h) * max(-s1, half4(0.0h));
    result += half4x4(-0.074846864h, 0.010901994h, 0.035149742h, 0.12106729h, -0.36042807h, -0.011231913h, 1.4317516h, 0.6400351h, 0.105860665h, -0.11587906h, -0.11065066h, 0.19126756h, 0.14132085h, 0.021570992h, -0.3618735h, -0.081163004h) * max(-s2, half4(0.0h));
    result += half4x4(-0.06937371h, 0.3815214h, 0.026842717h, -0.04051589h, -0.09472515h, -0.027198657h, -0.16502109h, 0.114273794h, -0.15207845h, -0.15054241h, -0.25099036h, -0.10871029h, 0.14311226h, 0.07640166h, 0.47051275h, 0.0447809h) * max(-s3, half4(0.0h));
    result += half4x4(-0.25960425h, 0.11150338h, -0.042022616h, -0.006633396h, -0.29595324h, -0.0149574205h, 0.09806478h, 0.03635802h, 0.26789796h, 0.41416678h, 0.05145585h, 0.61168057h, 0.019582301h, -0.118703716h, 0.13974573h, 0.04498941h) * max(-s4, half4(0.0h));
    result += half4x4(-0.04119621h, -0.15503803h, 0.33170196h, -0.1158483h, -0.06258357h, 0.2574262h, -0.07890287h, -0.6929032h, 0.004379942h, 0.097908296h, 0.009286624h, 0.27194506h, -0.2476702h, 0.13828708h, 0.05071857h, -0.43693772h) * max(-s5, half4(0.0h));
    result += half4x4(-0.010842703h, 0.13108006h, 0.30126816h, 0.20221521h, 0.018797455h, 0.0614624h, 0.11102966h, 0.019204421h, 0.09975456h, 0.04676902h, -0.044540443h, 0.118877h, -0.04871634h, -0.089208096h, 0.027455999h, 0.029557817h) * max(-s6, half4(0.0h));
    result += half4x4(-0.10421777h, 0.3135469h, 0.14557797h, 0.0497297h, 0.0034963787h, -0.20342828h, 0.08332032h, -0.09004643h, 0.06574797h, -0.14168271h, -0.08754358h, 0.30385306h, -0.3374016h, -0.4360316h, 0.15854433h, -0.24081887h) * max(-s7, half4(0.0h));
    result += half4x4(0.1407836h, 0.09678823h, -0.02240152h, -0.013985894h, 0.012281648h, -0.24124922h, -0.46433777h, -0.25915003h, 0.042200714h, -0.21701157h, -0.016618999h, 0.13135725h, -0.34656256h, -0.034729004h, -0.29246503h, -0.13514486h) * max(-s8, half4(0.0h));
    result += half4(-0.08458621h, -0.023144595h, -0.057707336h, -0.081382714h);
    outTex.write(result, gid);
}

// Anime4K-v4.0-Restore-CNN-Soft-(M)-Conv-4x3x3x8
kernel void anime4k_restore_m_2(
    texture2d<half, access::sample> conv_1 [[texture(0)]],
    texture2d<half, access::write> outTex [[texture(1)]],
    uint2 gid [[thread_position_in_grid]]
) {
    const float2 pos = pixelCenter(outTex, gid);
    const float2 d = 1.0f / textureSize(conv_1);
    const half4 s0 = conv_1.sample(linearClamp, pos + d * float2(-1.0f, -1.0f));
    const half4 s1 = conv_1.sample(linearClamp, pos + d * float2(-1.0f, 0.0f));
    const half4 s2 = conv_1.sample(linearClamp, pos + d * float2(-1.0f, 1.0f));
    const half4 s3 = conv_1.sample(linearClamp, pos + d * float2(0.0f, -1.0f));
    const half4 s4 = conv_1.sample(linearClamp, pos);
    const half4 s5 = conv_1.sample(linearClamp, pos + d * float2(0.0f, 1.0f));
    const half4 s6 = conv_1.sample(linearClamp, pos + d * float2(1.0f, -1.0f));
    const half4 s7 = conv_1.sample(linearClamp, pos + d * float2(1.0f, 0.0f));
    const half4 s8 = conv_1.sample(linearClamp, pos + d * float2(1.0f, 1.0f));
    half4 result = half4x4(0.27743992h, 0.04277345h, 0.019331178h, -0.7335445h, 0.006292013h, 0.19800001h, -0.0025032016h, 0.16098699h, -0.03186617h, -0.060173523h, 0.08878855h, -0.10669283h, 0.130609h, -0.068515256h, -0.03571823h, -0.13751523h) * max(s0, half4(0.0h));
    result += half4x4(-0.2430821h, -0.08233978h, 0.082374334h, 0.04843392h, -0.18989052h, -0.041925047h, 0.40021122h, -0.317836h, -0.13517766h, 0.032255337h, -0.0746507h, 0.22114721h, -0.045706213h, -0.12841983h, -0.27830583h, 0.05763077h) * max(s1, half4(0.0h));
    result += half4x4(-0.08436965h, -0.04967552h, -0.16798134h, -0.1539139h, -0.17429228h, -0.10166739h, 0.35864773h, 0.12873615h, -0.07667423h, 0.04985163h, 0.13391761h, -0.054322604h, 0.085659124h, -0.078792974h, 0.06481059h, 0.058667548h) * max(s2, half4(0.0h));
    result += half4x4(-0.17568155h, 0.56705236h, 0.056562193h, -0.020951264h, 0.005879628h, -0.2502103h, -0.19619654h, 0.019490348h, -0.14527243h, 0.16983634h, 0.049245857h, 0.18316677h, 0.055053137h, 0.10699275h, 0.0016993808h, 0.20105995h) * max(s3, half4(0.0h));
    result += half4x4(0.36284775h, -0.05856962h, -0.42545465h, 0.31931567h, -0.15698905h, -0.28837132h, -0.028697362h, -0.024917847h, 0.04317283h, 0.024557106h, -0.052158598h, 0.38654143h, -0.1782944h, 0.43094924h, -0.11738149h, 0.21554618h) * max(s4, half4(0.0h));
    result += half4x4(0.22645079h, -0.20319854h, 0.20733371h, -0.18697177h, -0.05167819h, -0.12845007h, 0.5543688h, 0.2453291h, 0.08027872h, -0.0628224h, -0.06593836h, -0.05795855h, -0.24527508h, 0.23632833h, -0.043366548h, 0.14135826h) * max(s5, half4(0.0h));
    result += half4x4(0.08384414h, 0.20807321h, 0.030559694h, -0.13640808h, -0.07641805h, -0.10919174h, -0.19799095h, -0.12955745h, 0.093737304h, -0.17856954h, 0.035103753h, -0.044699315h, -0.07255943h, -0.02331535h, 0.2059249h, 0.3058302h) * max(s6, half4(0.0h));
    result += half4x4(0.022345139h, 0.16286038h, -0.27228013h, -0.41105714h, -0.0014384583h, 0.089546144h, -0.08296848h, -0.0050463285h, 0.07038578h, -0.030679917h, 0.031246305h, 0.36761853h, -0.34799108h, -0.0405689h, -0.19182852h, 0.015853593h) * max(s7, half4(0.0h));
    result += half4x4(0.1021783h, -0.11396049h, -0.08733628h, -0.017449526h, 0.042015605h, -0.14808236h, 0.10072531h, -0.07403295h, 0.15276712h, -0.07807765h, -0.10013386h, -0.26110634h, -0.04858846h, 0.066066965h, 0.13598624h, 0.21687816h) * max(s8, half4(0.0h));
    result += half4x4(0.07041569h, -0.17775945h, 0.15697548h, -0.15425202h, -0.06569677h, -0.033233996h, 0.22596005h, -0.026170855h, -0.20729817h, 0.1316505h, -0.058410037h, 0.22166035h, 0.09107114h, -0.13078825h, -0.05639485h, -0.02716142h) * max(-s0, half4(0.0h));
    result += half4x4(0.057966787h, -0.15311252h, 0.095924966h, -0.055951685h, 0.082777694h, -0.08471956h, -0.39918202h, 0.10599212h, 0.102710955h, 0.21808124h, 0.12083635h, -0.38835892h, 0.031709857h, 0.13955092h, 0.12647778h, 0.011549966h) * max(-s1, half4(0.0h));
    result += half4x4(0.09810508h, -0.119743295h, 0.06166254h, 0.13595435h, 0.036198203h, -0.028710455h, -0.40789905h, -0.034894038h, -0.12622337h, 0.14379597h, 0.039958883h, 0.19636424h, 0.047094557h, -0.07987105h, -0.04905092h, -0.07875785h) * max(-s2, half4(0.0h));
    result += half4x4(0.34118712h, -0.2833933h, -0.045028314h, -0.40670308h, -0.01961924h, 0.37131935h, 0.29099533h, -0.19843055h, 0.18604252h, -0.0037280058h, 0.1091072h, -0.40579233h, 0.11422739h, -0.16490164h, -0.0022396361h, -0.21486944h) * max(-s3, half4(0.0h));
    result += half4x4(0.0010853866h, 0.2223109h, 0.2416471h, -0.33326814h, 0.2549397h, 0.6442047h, 0.18411863h, -0.19081281h, -0.43552014h, -0.1793875h, -0.58699155h, -0.01900168h, -0.26955804h, -0.071371995h, 0.07599079h, 0.27434483h) * max(-s4, half4(0.0h));
    result += half4x4(-0.19644544h, 0.14383379h, -0.2599538h, 0.001666124h, -0.16369823h, 0.009537702h, -0.3690974h, -0.048157427h, -0.2040159h, 0.01522431h, -0.11007749h, -0.07012568h, 0.17536888h, -0.012183123h, -0.17366478h, -0.15090804h) * max(-s5, half4(0.0h));
    result += half4x4(0.0855136h, 0.06863859h, -0.17249937h, -0.12850079h, 0.15325847h, 0.22742507h, 0.22535504h, 0.24032994h, -0.109522276h, 0.24135293h, -0.17784368h, 0.08172238h, -0.16143093h, 0.1358853h, -0.09399085h, 0.012180792h) * max(-s6, half4(0.0h));
    result += half4x4(-0.04346881h, 0.13367178h, 0.10387612h, 0.04705543h, -0.10315795h, 0.5816371h, -0.090529h, -0.017955385h, -0.09032907h, -0.52505773h, 0.10958755h, -0.26151448h, 0.17246644h, 0.011886279h, 0.3566306h, 0.32170597h) * max(-s7, half4(0.0h));
    result += half4x4(-0.27853554h, 0.1558035h, 0.070289604h, 0.17052644h, -0.31982365h, 0.29085326h, -0.09494764h, 0.2270542h, 0.10514691h, -0.24606484h, -0.02049181h, 0.126686h, 0.16719124h, 0.013080999h, -0.08577963h, -0.07057233h) * max(-s8, half4(0.0h));
    result += half4(0.0061747693h, -0.029145364h, -0.026801255h, 0.027419873h);
    outTex.write(result, gid);
}

// Anime4K-v4.0-Restore-CNN-Soft-(M)-Conv-4x3x3x8
kernel void anime4k_restore_m_3(
    texture2d<half, access::sample> conv_2 [[texture(0)]],
    texture2d<half, access::write> outTex [[texture(1)]],
    uint2 gid [[thread_position_in_grid]]
) {
    const float2 pos = pixelCenter(outTex, gid);
    const float2 d = 1.0f / textureSize(conv_2);
    const half4 s0 = conv_2.sample(linearClamp, pos + d * float2(-1.0f, -1.0f));
    const half4 s1 = conv_2.sample(linearClamp, pos + d * float2(-1.0f, 0.0f));
    const half4 s2 = conv_2.sample(linearClamp, pos + d * float2(-1.0f, 1.0f));
    const half4 s3 = conv_2.sample(linearClamp, pos + d * float2(0.0f, -1.0f));
    const half4 s4 = conv_2.sample(linearClamp, pos);
    const half4 s5 = conv_2.sample(linearClamp, pos + d * float2(0.0f, 1.0f));
    const half4 s6 = conv_2.sample(linearClamp, pos + d * float2(1.0f, -1.0f));
    const half4 s7 = conv_2.sample(linearClamp, pos + d * float2(1.0f, 0.0f));
    const half4 s8 = conv_2.sample(linearClamp, pos + d * float2(1.0f, 1.0f));
    half4 result = half4x4(0.07447851h, -0.07888509h, -0.28236163h, 0.2479792h, -0.065199964h, 0.24733023h, 0.099619575h, -0.26430824h, -0.03523585h, -0.03547245h, -0.10619345h, -0.25326422h, -0.116270036h, -0.065133184h, -0.30401528h, 0.01563764h) * max(s0, half4(0.0h));
    result += half4x4(-0.19106275h, -0.26104823h, -0.14457102h, -0.17298317h, 0.24148639h, -0.10950928h, 0.062851585h, 0.042540826h, 0.13287601h, 0.06975747h, 0.15848075h, -0.3854902h, -0.13132331h, -0.16468687h, -0.029844414h, 0.27754608h) * max(s1, half4(0.0h));
    result += half4x4(0.015378025h, -0.14203559h, 0.08058816h, 0.32896644h, -0.074871175h, -0.26611313h, -0.18830848h, 0.091641426h, -0.16522385h, -0.23424402h, -0.12279703h, -0.13343342h, -0.2509982h, -0.0554576h, 0.07286022h, -0.028823337h) * max(s2, half4(0.0h));
    result += half4x4(-0.13543738h, 0.049395677h, -0.015148539h, 0.13301241h, -0.12827122h, -0.012590744h, 0.012936948h, 0.008271658h, 0.12442749h, 0.3497426h, -0.16126058h, -0.2670464h, -0.010479037h, 0.07037434h, -0.15527055h, 0.13205245h) * max(s3, half4(0.0h));
    result += half4x4(-0.09535385h, -0.3931354h, 0.24716614h, -0.21284536h, 0.14652656h, 0.38149378h, -0.09607391h, 0.06350967h, 0.48615915h, 0.32634613h, 0.146291h, 0.2566475h, -0.40927815h, -0.05268087h, -0.04110691h, -0.0068722935h) * max(s4, half4(0.0h));
    result += half4x4(0.089152284h, -0.01860622h, 0.016856732h, 0.31244752h, 0.022529159h, -0.0071319416h, -0.09786801h, -0.13005258h, 0.1524636h, 0.21627748h, -0.07395979h, -0.087633945h, -0.38435504h, -0.08842507h, -0.0058702417h, -0.32936293h) * max(s5, half4(0.0h));
    result += half4x4(0.0816838h, 0.0012210817h, 0.28217188h, 0.36141106h, 0.0014665248h, -0.0636269h, 0.042035818h, -0.056671552h, -0.032501306h, -0.22908778h, -0.2067977h, -0.004497514h, -0.23052917h, 0.26728114h, 0.15353456h, -0.17732324h) * max(s6, half4(0.0h));
    result += half4x4(-0.17229734h, 0.0818218h, -0.10076918h, 0.030027041h, -0.14819005h, -0.085340135h, 0.050100215h, 0.05683199h, -0.12653661h, -0.036583595h, -0.32319903h, -0.15273796h, -0.15346588h, 0.20005536h, 0.23097478h, -0.19834782h) * max(s7, half4(0.0h));
    result += half4x4(0.055430107h, -0.2886931h, 0.361814h, 0.33160287h, -0.084407054h, 0.06254009h, -0.02332793h, -0.018134018h, -0.014879812h, 0.112346604h, -0.20686437h, -0.23408228h, -0.01091196h, -0.062669374h, 0.085567676h, 0.23738655h) * max(s8, half4(0.0h));
    result += half4x4(0.080383554h, -0.1172084h, 0.19703126h, 0.27777427h, -0.07559937h, -0.25445858h, 0.3450109h, -0.071967736h, 0.2034805h, 0.33716002h, 0.15314537h, -0.22953224h, 0.113631405h, -0.0058444734h, 0.2890972h, 0.06557255h) * max(-s0, half4(0.0h));
    result += half4x4(-0.17646056h, -0.025448758h, -0.14952567h, 0.017148364h, -0.15238142h, 0.1435677h, 0.20273875h, 0.22255951h, -0.011660059h, -0.003515217h, -0.17305166h, -0.13478355h, -0.06558679h, -0.032662887h, -0.20914736h, -0.5397283h) * max(-s1, half4(0.0h));
    result += half4x4(0.1679393h, -0.109410115h, -0.117427185h, 0.14982319h, -0.06457877h, -0.06607065h, 0.0018200208h, -0.0118605625h, 0.046539318h, -0.020642165h, -0.14413542h, -0.09530688h, 0.22196163h, -0.2187166h, -0.10759705h, 0.013234591h) * max(-s2, half4(0.0h));
    result += half4x4(-0.13220267h, -0.12540027h, 0.26163217h, 0.12791659h, 0.16204996h, -0.4023048h, -0.13485721h, -0.10187536h, 0.059764992h, 0.048170995h, -0.25281772h, 0.2090587h, -0.06542371h, -0.10791867h, -0.21286209h, -0.309109h) * max(-s3, half4(0.0h));
    result += half4x4(0.16233061h, 0.120428756h, -0.11460241h, 0.24531102h, -0.2670459h, -0.24195078h, -0.20964348h, -0.12930301h, -0.2343609h, -0.22543164h, -0.28909695h, -0.33560297h, 0.6009884h, 0.39171818h, -0.1276308h, -0.020736236h) * max(-s4, half4(0.0h));
    result += half4x4(0.40162864h, 0.045881115h, 0.032667033h, 0.31454235h, -0.17351128h, -0.009387306h, 0.17341217h, 0.30810982h, -0.025815086h, -0.10390133h, 0.012544771h, 0.036918722h, 0.34386298h, 0.23177734h, -0.046727546h, 0.20098232h) * max(-s5, half4(0.0h));
    result += half4x4(0.11541034h, -0.11647824h, -0.12874861h, 0.004921287h, -0.13921295h, -0.25733355h, -0.1112383h, -0.033295818h, 0.0035326157h, 0.3782048h, 0.055785846h, -0.1547331h, 0.17358719h, -0.2789715h, -0.13400431h, 0.1583795h) * max(-s6, half4(0.0h));
    result += half4x4(0.4130191h, -0.33944547h, -0.064674884h, 0.39617148h, -0.11483455h, -0.022601767h, 0.1129301h, -0.09713594h, 0.14681247h, 0.34442267h, 0.08721343h, -0.08309499h, 0.088704996h, -0.20943391h, -0.2891408h, 0.1709401h) * max(-s7, half4(0.0h));
    result += half4x4(0.19503653h, 0.17490312h, -0.23491044h, -0.028934423h, 0.04479765h, -0.0334551h, 0.0602648h, 0.0019939998h, 0.23314747h, 0.21557438h, 0.07273092h, 0.15467109h, -0.11194509h, 0.0736583h, -0.17628083h, -0.3851578h) * max(-s8, half4(0.0h));
    result += half4(0.022887055h, 0.01521631h, 0.17967467h, -0.0131908795h);
    outTex.write(result, gid);
}

// Anime4K-v4.0-Restore-CNN-Soft-(M)-Conv-4x3x3x8
kernel void anime4k_restore_m_4(
    texture2d<half, access::sample> conv_3 [[texture(0)]],
    texture2d<half, access::write> outTex [[texture(1)]],
    uint2 gid [[thread_position_in_grid]]
) {
    const float2 pos = pixelCenter(outTex, gid);
    const float2 d = 1.0f / textureSize(conv_3);
    const half4 s0 = conv_3.sample(linearClamp, pos + d * float2(-1.0f, -1.0f));
    const half4 s1 = conv_3.sample(linearClamp, pos + d * float2(-1.0f, 0.0f));
    const half4 s2 = conv_3.sample(linearClamp, pos + d * float2(-1.0f, 1.0f));
    const half4 s3 = conv_3.sample(linearClamp, pos + d * float2(0.0f, -1.0f));
    const half4 s4 = conv_3.sample(linearClamp, pos);
    const half4 s5 = conv_3.sample(linearClamp, pos + d * float2(0.0f, 1.0f));
    const half4 s6 = conv_3.sample(linearClamp, pos + d * float2(1.0f, -1.0f));
    const half4 s7 = conv_3.sample(linearClamp, pos + d * float2(1.0f, 0.0f));
    const half4 s8 = conv_3.sample(linearClamp, pos + d * float2(1.0f, 1.0f));
    half4 result = half4x4(-0.10233342h, -0.30233157h, 0.24238978h, -0.007108631h, 0.14248851h, 0.08486557h, 0.0028373515h, 0.122387215h, 0.10996857h, -0.17286511h, 0.19819227h, 0.07023527h, 0.07579955h, -0.16861476h, -0.210025h, 0.12760942h) * max(s0, half4(0.0h));
    result += half4x4(0.091181986h, -0.41497424h, -0.27567792h, -0.09938067h, -0.12210428h, 0.20617811h, -0.017644284h, -0.22552875h, 0.049019493h, -0.18990634h, 0.11057753h, -0.043193225h, -0.15278774h, -0.18331046h, -0.1837594h, 0.029758787h) * max(s1, half4(0.0h));
    result += half4x4(-0.1757096h, -0.199691h, -0.034743477h, -0.15369363h, -0.1701244h, -0.0459655h, 0.10508695h, -0.09795581h, 0.13464944h, 0.37202564h, 0.14706515h, 0.23416734h, 0.08302458h, 0.20696343h, -0.13935481h, 0.03092827h) * max(s2, half4(0.0h));
    result += half4x4(-0.49887478h, 0.24046332h, -0.029459715h, 0.17374687h, -0.15019977h, 0.31086043h, -0.28297687h, -0.22239804h, 0.12314376h, 0.11594825h, 0.17682782h, 0.09753434h, -0.26263535h, -0.12739435h, -0.57744014h, 0.087381124h) * max(s3, half4(0.0h));
    result += half4x4(0.08101439h, -0.16185337h, 0.112901986h, 0.24439482h, -0.44051018h, -0.70680356h, -0.23015513h, 0.63106006h, -0.08817581h, -0.057614524h, 0.15352182h, -0.049620207h, 0.17742544h, -0.49583626h, -0.3844133h, 0.18385352h) * max(s4, half4(0.0h));
    result += half4x4(0.17149475h, 0.31255633h, 0.19286609h, 0.21052869h, -0.11856372h, -0.032373343h, 0.06503625h, -0.31664965h, 0.040755365h, -0.027614031h, -0.33330554h, 0.40148625h, 0.056921627h, -0.27068445h, 0.047014963h, 0.103712596h) * max(s5, half4(0.0h));
    result += half4x4(-0.09326643h, 0.13677256h, 0.06390537h, 0.08080093h, -0.10685094h, 0.124757454h, 0.14696303h, 0.10871933h, -0.10971212h, 0.01655797h, -0.11052674h, -0.17361104h, 0.015513338h, -0.1917502h, -0.26384255h, -0.022672707h) * max(s6, half4(0.0h));
    result += half4x4(0.032367155h, -0.087523445h, -0.06951093h, -0.08128242h, 0.2627859h, 0.14933161h, 0.3114999h, -0.007791172h, -0.4146471h, -0.2530298h, -0.43175155h, -0.06878434h, 0.5724947h, 0.25498095h, 0.4838959h, 0.15076154h) * max(s7, half4(0.0h));
    result += half4x4(-0.13427481h, -0.10134261h, 0.087439895h, 0.015921364h, 0.15421022h, 0.20205952h, 0.22928835h, -0.07339068h, -0.33318612h, -0.17467582h, -0.04758165h, 0.11858059h, 0.17408857h, -0.099393494h, -0.06389948h, -0.06494366h) * max(s8, half4(0.0h));
    result += half4x4(0.15349221h, 0.08508258h, -0.09294437h, -0.03204993h, -0.22561033h, -0.15088828h, -0.020105945h, 0.10041996h, -0.024723593h, 0.06610271h, -0.24423431h, -0.050512858h, -0.100530736h, 0.16394953h, 0.16365045h, -0.012055956h) * max(-s0, half4(0.0h));
    result += half4x4(0.16342951h, 0.23113559h, 0.21289586h, 0.28391558h, 0.052211206h, -0.17983536h, -0.008415342h, 0.08977486h, -0.054481823h, 0.17506577h, -0.14162593h, -0.070448756h, 0.093877845h, 0.05161232h, -0.25006327h, 0.007014646h) * max(-s1, half4(0.0h));
    result += half4x4(0.104965575h, 0.20048036h, 0.024134496h, 0.5442797h, 0.19958296h, -0.05165447h, 0.076928124h, 0.030868227h, -0.0563495h, -0.19757621h, 0.10801544h, -0.24202053h, 0.0067657093h, -0.17784451h, -0.03134409h, -0.06741009h) * max(-s2, half4(0.0h));
    result += half4x4(0.33347723h, -0.12338564h, 0.23495969h, -0.23091966h, 0.059872203h, 0.028045453h, -0.06781438h, 0.111325614h, -0.21861015h, -0.030451605h, -0.04267672h, -0.0039260075h, 0.0911101h, 0.054191053h, -0.08498816h, 0.04810343h) * max(-s3, half4(0.0h));
    result += half4x4(-0.05028896h, 0.21515386h, 0.16005337h, -0.32279232h, 0.19178568h, 0.779363h, -0.12682606h, -0.4378189h, 0.37980273h, 0.063021325h, 0.19370794h, -0.05618088h, -0.00088428083h, 0.29736623h, 0.24649377h, -0.0021625878h) * max(-s4, half4(0.0h));
    result += half4x4(-0.45007992h, -0.16040307h, -0.1714593h, -0.16251564h, 0.070867635h, 0.21317895h, -0.070962h, 0.17147541h, -0.27786884h, -0.33259448h, -0.022767346h, -0.17967366h, 0.21208113h, 0.19740848h, 0.16877973h, 0.09630738h) * max(-s5, half4(0.0h));
    result += half4x4(0.09235827h, -0.35231477h, -0.093315996h, -0.035850406h, -0.08311695h, 0.054329164h, 0.17788444h, -0.020736141h, -0.03739786h, -0.1678283h, 0.12676615h, 0.17182353h, 0.17408027h, 0.07699043h, 0.095501214h, 0.0069830767h) * max(-s6, half4(0.0h));
    result += half4x4(-0.16631392h, -0.16925642h, -0.17081848h, 0.017719474h, -0.20530944h, 0.19215193h, -0.039511178h, -0.08296625h, 0.2240653h, 0.100644305h, 0.2901835h, 0.32166973h, -0.10026419h, -0.14864013h, -0.19926691h, -0.11607018h) * max(-s7, half4(0.0h));
    result += half4x4(-0.13750182h, 0.07445518h, -0.033964884h, -0.085812084h, -0.03903257h, -0.054933593h, 0.06765632h, 0.064338475h, 0.27182797h, 0.07721309h, -0.0334218h, -0.19344835h, -0.14405386h, 0.046106674h, 0.16596143h, 0.0879945h) * max(-s8, half4(0.0h));
    result += half4(0.049844168h, 0.02670437h, 0.050967637h, -0.10779561h);
    outTex.write(result, gid);
}

// Anime4K-v4.0-Restore-CNN-Soft-(M)-Conv-4x3x3x8
kernel void anime4k_restore_m_5(
    texture2d<half, access::sample> conv_4 [[texture(0)]],
    texture2d<half, access::write> outTex [[texture(1)]],
    uint2 gid [[thread_position_in_grid]]
) {
    const float2 pos = pixelCenter(outTex, gid);
    const float2 d = 1.0f / textureSize(conv_4);
    const half4 s0 = conv_4.sample(linearClamp, pos + d * float2(-1.0f, -1.0f));
    const half4 s1 = conv_4.sample(linearClamp, pos + d * float2(-1.0f, 0.0f));
    const half4 s2 = conv_4.sample(linearClamp, pos + d * float2(-1.0f, 1.0f));
    const half4 s3 = conv_4.sample(linearClamp, pos + d * float2(0.0f, -1.0f));
    const half4 s4 = conv_4.sample(linearClamp, pos);
    const half4 s5 = conv_4.sample(linearClamp, pos + d * float2(0.0f, 1.0f));
    const half4 s6 = conv_4.sample(linearClamp, pos + d * float2(1.0f, -1.0f));
    const half4 s7 = conv_4.sample(linearClamp, pos + d * float2(1.0f, 0.0f));
    const half4 s8 = conv_4.sample(linearClamp, pos + d * float2(1.0f, 1.0f));
    half4 result = half4x4(0.034357008h, 0.00082413113h, -0.13382089h, -0.05066409h, 0.26684088h, -0.31363875h, 0.073608615h, 0.20824149h, 0.21509308h, -0.07118628h, 0.11287014h, -0.09817389h, 0.16107765h, 0.17146803h, -0.13836654h, -0.05962866h) * max(s0, half4(0.0h));
    result += half4x4(0.029981667h, 0.08738892h, 0.17735903h, 0.15817277h, 0.041752994h, -0.20031185h, 0.064203605h, 0.48786053h, -0.0033609737h, -0.42522693h, 0.058846988h, 0.22180536h, 0.17181319h, 0.13097888h, -0.059532285h, 0.062227458h) * max(s1, half4(0.0h));
    result += half4x4(0.13188283h, 0.07971828h, 0.28278515h, 0.038570832h, -0.12815465h, 0.29860008h, -0.2785862h, -0.07612298h, -0.14369671h, 0.12457525h, 0.11982623h, -0.018675303h, 0.14936846h, 0.1284789h, -0.0042489986h, 0.042810377h) * max(s2, half4(0.0h));
    result += half4x4(0.2892425h, -0.20834558h, 0.07358541h, -0.11190968h, -0.16300741h, 0.15674856h, -0.04297203h, -0.29218298h, -0.036296643h, -0.052267153h, -0.22889943h, -0.21203549h, -0.03553075h, -0.20343691h, -0.07413655h, -0.092966415h) * max(s3, half4(0.0h));
    result += half4x4(0.2484468h, -0.23412868h, -0.070199326h, 0.2061922h, 0.5047224h, -0.48216155h, -0.5792768h, 0.610787h, 0.023935676h, -0.040435325h, -0.1238493h, -0.09576053h, -0.26183444h, 0.14510648h, 0.5365255h, 0.5499143h) * max(s4, half4(0.0h));
    result += half4x4(-0.058255754h, 0.08133753h, -0.18663554h, 0.26190025h, 0.26006857h, -0.007619795h, 0.14585225h, 0.073580734h, -0.0396066h, 0.2821596h, 0.31778112h, -0.029853562h, -0.19703479h, 0.17809318h, 0.21089044h, -0.106730856h) * max(s5, half4(0.0h));
    result += half4x4(0.20549655h, -0.05962688h, 0.1432124h, 0.013446325h, -0.19064854h, 0.061387196h, 0.1792527h, 0.0010619498h, -0.1456842h, 0.18950678h, -0.13990986h, -0.37644413h, -0.083257h, -0.2937246h, 0.032096215h, 0.14719158h) * max(s6, half4(0.0h));
    result += half4x4(-0.26601696h, 0.4242341h, -0.073702715h, -0.3221337h, 0.026037043h, -0.0117916465h, -0.024286825h, 0.23183465h, -0.030869482h, -0.045915652h, -0.040611852h, 0.11372697h, -0.25404635h, 0.21859063h, 0.13869432h, 0.19651218h) * max(s7, half4(0.0h));
    result += half4x4(-0.028276298h, -0.11217159h, 0.27144867h, -0.010531775h, 0.11032058h, -0.09957206h, 0.12570262h, 0.14724332h, 0.08758557h, -0.11042305h, 0.025948172h, -0.010910802h, -0.029466914h, -0.041135952h, -0.017091949h, 0.05501236h) * max(s8, half4(0.0h));
    result += half4x4(-0.12688768h, -0.19051413h, 0.052141912h, -0.13618521h, -0.16320245h, -0.1601866h, 0.16207355h, -0.023218745h, 0.2103894h, -0.06212745h, -0.07042835h, 0.0996637h, -0.1763831h, 0.13890013h, -0.12125462h, -0.105104685h) * max(-s0, half4(0.0h));
    result += half4x4(0.10485512h, -0.49283037h, -0.504295h, 0.009089699h, -0.17389494h, -0.12835866h, 0.14188384h, -0.22946316h, 0.006298799h, -0.0348454h, -0.0852419h, 0.17956656h, -0.08088888h, 0.35675287h, 0.16014415h, -0.055372503h) * max(-s1, half4(0.0h));
    result += half4x4(-0.17157564h, 0.1557075h, -0.17681694h, 0.14834762h, -0.13708206h, 0.101721555h, 0.17070566h, -0.22522852h, 0.08100986h, -0.23204406h, -0.38926315h, -0.13165781h, 0.1040296h, -0.045591615h, 0.15745829h, -0.10410621h) * max(-s2, half4(0.0h));
    result += half4x4(-0.20517144h, 0.35896194h, -0.0010962893h, -0.18043008h, -0.016253468h, 0.035292216h, 0.06781499h, 0.015984116h, -0.20261237h, -0.28905126h, 0.007414641h, 0.008870292h, 0.52166605h, -0.0996688h, -0.23151648h, 0.2811893h) * max(-s3, half4(0.0h));
    result += half4x4(0.013482173h, -0.04891998h, -0.06094191h, -0.14416319h, -0.00087873987h, 0.11979091h, 0.06457245h, -0.2305623h, -0.1476981h, 0.2634587h, -0.058895197h, -0.07394766h, -0.27173743h, 0.7530214h, 0.037599873h, 0.22086331h) * max(-s4, half4(0.0h));
    result += half4x4(-0.10357755h, 0.23899554h, 0.034912035h, -0.14336212h, -0.019786308h, -0.085470654h, -0.03096524h, 0.108783185h, 0.28971127h, 0.24527478h, -0.19110362h, -0.49510127h, -0.15574701h, 0.10968643h, -0.13727877h, 0.04502924h) * max(-s5, half4(0.0h));
    result += half4x4(-0.10808282h, -0.079148844h, -0.3244773h, -0.2210664h, -0.0062175165h, 0.1303082h, 0.012592612h, -0.38039228h, 0.26899642h, -0.16624425h, -0.04438198h, 0.42067865h, -0.13381268h, 0.03408099h, -0.2999706h, -0.3817641h) * max(-s6, half4(0.0h));
    result += half4x4(0.030872926h, -0.26852018h, -0.14650428h, 0.16869825h, -0.19185568h, -0.06341456h, 0.12261606h, -0.26597574h, 0.44865233h, 0.21416639h, 0.40359476h, 0.12814924h, 0.2542566h, -0.23348318h, -0.43142912h, -0.35113996h) * max(-s7, half4(0.0h));
    result += half4x4(-0.03364283h, 0.11002299h, 0.3311268h, -0.14580412h, -0.10348537h, 0.13331696h, -0.0793144h, -0.04116661h, 0.040704627h, -0.14875266h, -0.09259674h, -0.062087066h, 0.063962296h, 0.18420577h, -0.085616685h, -0.16555141h) * max(-s8, half4(0.0h));
    result += half4(-0.037546165h, -0.015675364h, 0.13989694h, 0.027605768h);
    outTex.write(result, gid);
}

// Anime4K-v4.0-Restore-CNN-Soft-(M)-Conv-4x3x3x8
kernel void anime4k_restore_m_6(
    texture2d<half, access::sample> conv_5 [[texture(0)]],
    texture2d<half, access::write> outTex [[texture(1)]],
    uint2 gid [[thread_position_in_grid]]
) {
    const float2 pos = pixelCenter(outTex, gid);
    const float2 d = 1.0f / textureSize(conv_5);
    const half4 s0 = conv_5.sample(linearClamp, pos + d * float2(-1.0f, -1.0f));
    const half4 s1 = conv_5.sample(linearClamp, pos + d * float2(-1.0f, 0.0f));
    const half4 s2 = conv_5.sample(linearClamp, pos + d * float2(-1.0f, 1.0f));
    const half4 s3 = conv_5.sample(linearClamp, pos + d * float2(0.0f, -1.0f));
    const half4 s4 = conv_5.sample(linearClamp, pos);
    const half4 s5 = conv_5.sample(linearClamp, pos + d * float2(0.0f, 1.0f));
    const half4 s6 = conv_5.sample(linearClamp, pos + d * float2(1.0f, -1.0f));
    const half4 s7 = conv_5.sample(linearClamp, pos + d * float2(1.0f, 0.0f));
    const half4 s8 = conv_5.sample(linearClamp, pos + d * float2(1.0f, 1.0f));
    half4 result = half4x4(-0.35835463h, 0.038305778h, -0.10198824h, -0.021951782h, 0.02142098h, -0.072417736h, -0.2577152h, 0.054713376h, 0.075116105h, -0.21191697h, -0.1213158h, -0.105036296h, 0.12030758h, -0.17591658h, 0.1726511h, 0.17754573h) * max(s0, half4(0.0h));
    result += half4x4(0.32325825h, 0.19869742h, 0.333873h, 0.39670366h, 0.20716824h, 0.09557955h, 0.120742686h, -0.2271023h, 0.37509173h, -0.031341635h, 0.10247365h, 0.031520665h, -0.092765376h, -0.13535516h, 0.8333728h, 0.05886494h) * max(s1, half4(0.0h));
    result += half4x4(-0.17573749h, 0.16768494h, 0.021141645h, 0.19668253h, 0.21080776h, 0.31503728h, -0.26834h, 0.19103156h, 0.21946241h, 0.14559007h, -0.09761235h, -0.23565038h, -0.49393657h, -0.5332298h, 0.09806347h, 0.054431103h) * max(s2, half4(0.0h));
    result += half4x4(-0.042109374h, -0.05564321h, 0.27586877h, 0.010382545h, 0.007322007h, 0.13193823h, -0.18262729h, 0.06399193h, 0.14174329h, 0.3898842h, -0.10398105h, 0.01846146h, -0.24542394h, -0.13020967h, -0.16491668h, -0.03544872h) * max(s3, half4(0.0h));
    result += half4x4(-0.15291597h, 0.1566557h, 0.14745249h, -0.23258151h, 0.17843612h, 0.15885495h, -0.691466h, -0.41177312h, 0.40330106h, -0.07991953h, 0.2832403h, 0.10656986h, -0.19571523h, 0.3670614h, -0.62296015h, -0.5666968h) * max(s4, half4(0.0h));
    result += half4x4(-0.17513512h, 0.011393021h, -0.44352317h, -0.059153114h, -0.2227142h, -0.033094753h, 0.09624524h, 0.051315393h, 0.2632246h, 0.09945105h, 0.042561427h, -0.1234722h, 0.23755905h, -0.506999h, 0.114180565h, 0.27887583h) * max(s5, half4(0.0h));
    result += half4x4(-0.459564h, -0.120326266h, 0.17507194h, 0.06701153h, -0.14124362h, -0.36653697h, -0.2856802h, -0.22955593h, -0.08515889h, 0.18788262h, 0.23427077h, 0.021544341h, 0.31996533h, -0.2668834h, 0.08469808h, -0.01347926h) * max(s6, half4(0.0h));
    result += half4x4(-0.14092083h, -0.31244513h, -0.044023518h, 0.013948701h, 0.33119613h, -0.011959397h, -0.1494438h, -0.111066826h, -0.11994278h, 0.116068155h, -0.13032633h, -0.037004936h, 0.13851176h, -0.006655432h, -0.39841232h, -0.079951204h) * max(s7, half4(0.0h));
    result += half4x4(-0.08959123h, 0.18297827h, -0.0763483h, 0.11364159h, -0.04361797h, -0.029816678h, -0.19314721h, -0.03484794h, 0.044681285h, 0.04669291h, -0.30017474h, -0.07453036h, 0.090825416h, -0.27414632h, 0.36355078h, 0.15742934h) * max(s8, half4(0.0h));
    result += half4x4(0.18470702h, 0.113800436h, -0.18546791h, 0.044184085h, 0.12490399h, 0.1826781h, -0.01313173h, -0.19048993h, -0.026458051h, -0.1693334h, 0.21958382h, 0.030458853h, -0.059242606h, 0.039351143h, -0.061676584h, -0.06904634h) * max(-s0, half4(0.0h));
    result += half4x4(-0.114877924h, -0.03781683h, -0.19207929h, 0.007679428h, 0.2409049h, 0.2965285h, -0.38395065h, 0.11604976h, -0.22588749h, 0.48505852h, 0.09866521h, -0.2585994h, -0.011380872h, -0.018334057h, -0.047188547h, 0.3038583h) * max(-s1, half4(0.0h));
    result += half4x4(-0.2783936h, -0.17609318h, 0.4904369h, -0.31848624h, 0.39725313h, 0.082951784h, -0.15595853h, -0.007526218h, 0.2355193h, -0.30003366h, -0.27686292h, 0.120900005h, -0.1223885h, 0.40760317h, 0.0013726618h, -0.24877374h) * max(-s2, half4(0.0h));
    result += half4x4(0.1580051h, -0.044973504h, 0.00053594523h, -0.057797022h, 0.18895927h, 0.23527777h, -0.18095906h, -0.076961614h, 0.2544444h, -0.05932328h, 0.13717431h, -0.024487074h, 0.33157274h, -0.09072586h, -0.004386734h, -0.05180953h) * max(-s3, half4(0.0h));
    result += half4x4(-0.21685815h, 0.061656334h, -0.066127226h, 0.24831405h, 0.26001146h, 0.046466008h, -0.047196623h, 0.13538954h, -0.06449239h, 0.45951647h, -0.13132116h, -0.7079741h, -0.06683439h, -0.47628635h, 0.42461708h, 0.6475073h) * max(-s4, half4(0.0h));
    result += half4x4(0.2590011h, -0.26020283h, 0.0005333198h, 0.01555692h, 0.37920526h, 0.29205114h, -0.20281325h, -0.1455974h, 0.056119893h, 0.022032745h, -0.30095813h, 0.48154855h, -0.35761952h, 0.07582935h, 0.12462687h, 0.068093665h) * max(-s5, half4(0.0h));
    result += half4x4(0.20434918h, 0.26690874h, 0.028224666h, 0.042565826h, 0.037406113h, 0.5059272h, -0.0047208676h, 0.0019095197h, 0.16626422h, -0.23407575h, -0.072687164h, 0.00063299487h, -0.10172441h, -0.11645544h, 0.008715937h, -0.012423992h) * max(-s6, half4(0.0h));
    result += half4x4(0.08269191h, 0.116322584h, -0.08155921h, -0.04790326h, 0.09546776h, 0.3632936h, -0.08139031h, -0.10399187h, 0.06618616h, -0.26862565h, 0.25058737h, 0.0410593h, -0.07191658h, -0.20559746h, 0.21857823h, 0.12776822h) * max(-s7, half4(0.0h));
    result += half4x4(0.54989135h, 0.38051483h, 0.015739547h, -0.0068143173h, 0.26107135h, 0.2585036h, -0.12345306h, -0.13934542h, -0.19018838h, 0.2730626h, 0.42644337h, 0.16693048h, -0.15189888h, 0.023638237h, 0.11272267h, 0.039560657h) * max(-s8, half4(0.0h));
    result += half4(-0.20554838h, -0.10647836h, -0.02824578h, 0.08658529h);
    outTex.write(result, gid);
}

// Anime4K-v4.0-Restore-CNN-Soft-(M)-Conv-3x1x1x56
kernel void anime4k_restore_m_7(
    texture2d<half, access::sample> mainTex [[texture(0)]],
    texture2d<half, access::sample> conv [[texture(1)]],
    texture2d<half, access::sample> conv_1 [[texture(2)]],
    texture2d<half, access::sample> conv_2 [[texture(3)]],
    texture2d<half, access::sample> conv_3 [[texture(4)]],
    texture2d<half, access::sample> conv_4 [[texture(5)]],
    texture2d<half, access::sample> conv_5 [[texture(6)]],
    texture2d<half, access::sample> conv_6 [[texture(7)]],
    texture2d<half, access::write> outTex [[texture(8)]],
    uint2 gid [[thread_position_in_grid]]
) {
    const float2 pos = pixelCenter(outTex, gid);
    const half4 s0 = conv.sample(linearClamp, pos);
    const half4 s1 = conv_1.sample(linearClamp, pos);
    const half4 s2 = conv_2.sample(linearClamp, pos);
    const half4 s3 = conv_3.sample(linearClamp, pos);
    const half4 s4 = conv_4.sample(linearClamp, pos);
    const half4 s5 = conv_5.sample(linearClamp, pos);
    const half4 s6 = conv_6.sample(linearClamp, pos);
    half4 result = half4x4(-0.030150581h, -0.002168429h, 0.014918388h, 0.0h, 0.020940892h, 0.04591048h, 0.049137186h, 0.0h, 0.111167125h, 0.05311203h, 0.0625381h, 0.0h, 0.020043287h, 0.04785493h, 0.040921766h, 0.0h) * max(s0, half4(0.0h));
    result += half4x4(0.04158565h, -0.008488135h, 0.0020472286h, 0.0h, 0.049123142h, -0.055042226h, -0.06489915h, 0.0h, 0.09238876h, 0.10387972h, 0.09576964h, 0.0h, -0.054776173h, -0.098954335h, -0.09018853h, 0.0h) * max(-s0, half4(0.0h));
    result += half4x4(0.2081418h, 0.08273068h, 0.040325668h, 0.0h, -0.09937802h, -0.13162258h, -0.13989717h, 0.0h, -0.13983749h, 0.01309777h, 0.0023888077h, 0.0h, -0.18937743h, -0.07021057h, -0.047152344h, 0.0h) * max(s1, half4(0.0h));
    result += half4x4(-0.09646629h, 0.080605574h, 0.10463501h, 0.0h, 0.22579835h, 0.24077554h, 0.22600271h, 0.0h, 0.049726978h, 0.015292378h, -0.0047161994h, 0.0h, 0.16281025h, 0.048491795h, 0.038338162h, 0.0h) * max(-s1, half4(0.0h));
    result += half4x4(-0.09772107h, -0.043998875h, -0.054745924h, 0.0h, -0.1257736h, -0.13175423h, -0.10889618h, 0.0h, -0.015900036h, 0.07074481h, 0.08210496h, 0.0h, -0.11321135h, -0.12526917h, -0.105605066h, 0.0h) * max(s2, half4(0.0h));
    result += half4x4(0.14187162h, 0.14032297h, 0.13016908h, 0.0h, 0.018954534h, 0.016011704h, 0.010169183h, 0.0h, 0.04762765h, -0.044460997h, -0.06499567h, 0.0h, 0.11133751h, 0.09464176h, 0.08865274h, 0.0h) * max(-s2, half4(0.0h));
    result += half4x4(-0.16567162h, -0.1744712h, -0.1637222h, 0.0h, -0.02412003h, 0.0074480795h, 0.007903436h, 0.0h, -0.06161098h, -0.046788957h, -0.03971239h, 0.0h, 0.030736001h, 0.036460854h, 0.03660504h, 0.0h) * max(s3, half4(0.0h));
    result += half4x4(0.084027h, 0.10024112h, 0.08152756h, 0.0h, 0.005087354h, -0.026047802h, -0.027264625h, 0.0h, 0.10519243h, 0.08977278h, 0.077558964h, 0.0h, -0.052826345h, -0.06602686h, -0.055083472h, 0.0h) * max(-s3, half4(0.0h));
    result += half4x4(0.007862721h, 0.009936555h, 0.012004831h, 0.0h, -0.042322706h, -0.061728776h, -0.05359773h, 0.0h, 0.030532641h, 0.045623366h, 0.04214089h, 0.0h, 0.030569768h, 0.011892851h, 0.0074041556h, 0.0h) * max(s4, half4(0.0h));
    result += half4x4(0.03948997h, 0.043119986h, 0.039943404h, 0.0h, 0.0526772h, 0.06820589h, 0.058139592h, 0.0h, -0.062081397h, -0.06755701h, -0.054816127h, 0.0h, -0.004076369h, 0.0061744447h, 0.016273081h, 0.0h) * max(-s4, half4(0.0h));
    result += half4x4(0.0071622543h, 0.004829105h, -0.002032197h, 0.0h, -0.048541367h, -0.059043564h, -0.05662218h, 0.0h, 0.0015553127h, 0.009178359h, 0.009577062h, 0.0h, 0.114169896h, 0.1349016h, 0.11432262h, 0.0h) * max(s5, half4(0.0h));
    result += half4x4(0.019324556h, 0.028323999h, 0.027396113h, 0.0h, 0.016746879h, 0.01608199h, 0.026891617h, 0.0h, 0.12068619h, 0.13617857h, 0.113496214h, 0.0h, -0.013930715h, -0.014250072h, -0.00824306h, 0.0h) * max(-s5, half4(0.0h));
    result += half4x4(-0.0024534757h, -0.0064973077h, -0.007905654h, 0.0h, -0.019158727h, -0.024820521h, -0.020509848h, 0.0h, -0.09608131h, -0.11177871h, -0.10503465h, 0.0h, -0.011210447h, -0.010875943h, -0.015295865h, 0.0h) * max(s6, half4(0.0h));
    result += half4x4(0.09681486h, 0.113604136h, 0.10416855h, 0.0h, -0.08199983h, -0.09013433h, -0.08562243h, 0.0h, 0.041304465h, 0.048315883h, 0.042945288h, 0.0h, -0.09863276h, -0.117853515h, -0.09870226h, 0.0h) * max(-s6, half4(0.0h));
    result += half4(-0.0039074384h, -0.0085585555h, -0.0132283475h, 0.0h);
    result += mainTex.sample(linearClamp, pos);
    outTex.write(result, gid);
}

// Anime4K-v4.0-Restore-CNN-Soft-(S)-Conv-4x3x3x3
kernel void anime4k_restore_s_0(
    texture2d<half, access::sample> mainTex [[texture(0)]],
    texture2d<half, access::write> outTex [[texture(1)]],
    uint2 gid [[thread_position_in_grid]]
) {
    const float2 pos = pixelCenter(outTex, gid);
    const float2 d = 1.0f / textureSize(mainTex);
    const half4 s0 = mainTex.sample(linearClamp, pos + d * float2(-1.0f, -1.0f));
    const half4 s1 = mainTex.sample(linearClamp, pos + d * float2(-1.0f, 0.0f));
    const half4 s2 = mainTex.sample(linearClamp, pos + d * float2(-1.0f, 1.0f));
    const half4 s3 = mainTex.sample(linearClamp, pos + d * float2(0.0f, -1.0f));
    const half4 s4 = mainTex.sample(linearClamp, pos);
    const half4 s5 = mainTex.sample(linearClamp, pos + d * float2(0.0f, 1.0f));
    const half4 s6 = mainTex.sample(linearClamp, pos + d * float2(1.0f, -1.0f));
    const half4 s7 = mainTex.sample(linearClamp, pos + d * float2(1.0f, 0.0f));
    const half4 s8 = mainTex.sample(linearClamp, pos + d * float2(1.0f, 1.0f));
    half4 result = half4x4(0.10922428h, -0.16249932h, 0.15452726h, -0.15669551h, 0.053448875h, -0.16528402h, 0.01697721h, -0.049275912h, 0.20947173h, -0.10576949h, 0.19738325h, -0.025417482h, 0.0h, 0.0h, 0.0h, 0.0h) * s0;
    result += half4x4(-0.3285196h, 0.15909512h, -0.5273671h, 0.23778777h, -0.40508887h, -0.0609677h, -0.4188177h, 0.11137456h, -0.24131267h, 0.10453423h, -0.36216277h, 0.053446792h, 0.0h, 0.0h, 0.0h, 0.0h) * s1;
    result += half4x4(0.23072472h, -0.082083695h, -0.0041477727h, -0.09136237h, 0.11958912h, -0.312698h, -0.15842685h, -0.013882424h, 0.10933724h, 0.017880991h, -0.022167003h, 0.014662608h, 0.0h, 0.0h, 0.0h, 0.0h) * s2;
    result += half4x4(-0.2789985h, 0.054727737h, 0.22577816h, -0.49625716h, -0.48472273h, -0.011525487h, 0.5354349h, -0.08814955h, -0.27021924h, -0.044563178h, 0.008232271h, -0.13480483h, 0.0h, 0.0h, 0.0h, 0.0h) * s3;
    result += half4x4(-0.18203105h, 0.09277001h, 0.27071548h, -0.17773713h, -0.4335171h, 1.2275106h, -0.07663438h, -0.29020032h, 0.011992759h, 0.060106967h, 0.11002492h, -0.046098012h, 0.0h, 0.0h, 0.0h, 0.0h) * s4;
    result += half4x4(0.08363418h, 0.063420765h, -0.10278259h, 0.09357691h, 0.38670546h, 0.13577081h, 0.048631024h, -0.024960777h, 0.0846784h, -0.057097007h, 0.06049236h, 0.042082917h, 0.0h, 0.0h, 0.0h, 0.0h) * s5;
    result += half4x4(0.12315548h, -0.056513585h, -0.09826642h, -0.17079762h, 0.06479095h, -0.36984903h, -0.12512982h, 0.042867575h, 0.08360464h, 0.12835538h, -0.005067881h, 0.02542005h, 0.0h, 0.0h, 0.0h, 0.0h) * s6;
    result += half4x4(0.18997705h, 0.086363226h, -0.0007131526h, 0.19858918h, 0.39745626h, -0.0090341605h, 0.27864447h, 0.20052041h, 0.010576528h, -0.089242525h, -0.025109483h, -0.030768145h, 0.0h, 0.0h, 0.0h, 0.0h) * s7;
    result += half4x4(0.05427315h, -0.060894873h, 0.06548642h, 0.095537595h, 0.29116166h, -0.16159569h, -0.13293959h, -0.112566955h, 0.0059667625h, 0.016041303h, 0.03831561h, 0.09869594h, 0.0h, 0.0h, 0.0h, 0.0h) * s8;
    result += half4(0.0113532655h, -0.06449327h, 0.035503868h, 0.5683031h);
    outTex.write(result, gid);
}

// Anime4K-v4.0-Restore-CNN-Soft-(S)-Conv-4x3x3x8
kernel void anime4k_restore_s_1(
    texture2d<half, access::sample> conv [[texture(0)]],
    texture2d<half, access::write> outTex [[texture(1)]],
    uint2 gid [[thread_position_in_grid]]
) {
    const float2 pos = pixelCenter(outTex, gid);
    const float2 d = 1.0f / textureSize(conv);
    const half4 s0 = conv.sample(linearClamp, pos + d * float2(-1.0f, -1.0f));
    const half4 s1 = conv.sample(linearClamp, pos + d * float2(-1.0f, 0.0f));
    const half4 s2 = conv.sample(linearClamp, pos + d * float2(-1.0f, 1.0f));
    const half4 s3 = conv.sample(linearClamp, pos + d * float2(0.0f, -1.0f));
    const half4 s4 = conv.sample(linearClamp, pos);
    const half4 s5 = conv.sample(linearClamp, pos + d * float2(0.0f, 1.0f));
    const half4 s6 = conv.sample(linearClamp, pos + d * float2(1.0f, -1.0f));
    const half4 s7 = conv.sample(linearClamp, pos + d * float2(1.0f, 0.0f));
    const half4 s8 = conv.sample(linearClamp, pos + d * float2(1.0f, 1.0f));
    half4 result = half4x4(-0.027102098h, 0.2640691h, 0.1169015h, 0.030902913h, 0.15404584h, 0.1361459h, -0.38066056h, 0.096569136h, -0.111836195h, -0.0051853824h, -0.0996669h, -0.23538585h, -0.07060754h, -0.18889332h, -0.10793357h, -0.15154232h) * max(s0, half4(0.0h));
    result += half4x4(0.1378689h, 0.21024452h, 0.010976513h, 0.0179521h, -0.05993059h, -0.28364083h, 0.24486947h, 0.21347582h, -0.12522404h, -0.16091396h, 0.15499291h, 0.08353191h, -0.03342411h, -0.08964405h, 0.25111282h, -0.07550899h) * max(s1, half4(0.0h));
    result += half4x4(-0.06398718h, 0.05763278h, 0.021394925h, 0.14780094h, -0.033050716h, 0.03346528h, -0.0846797h, 0.0125302235h, 0.18018652h, 0.24586707h, 0.050538495h, 0.09879243h, -0.100035876h, 0.043505374h, 0.042692907h, -0.08768257h) * max(s2, half4(0.0h));
    result += half4x4(-0.11572878h, 0.0545887h, 0.16437739h, 0.2775331h, 0.10323911h, -0.18938646h, -0.17097469h, -0.188723h, 0.085762165h, 0.14605838h, -0.15568069h, -0.16947642h, 0.09042493h, -0.087587915h, -0.041969277h, 0.27252352h) * max(s3, half4(0.0h));
    result += half4x4(0.21475963h, -0.018211678h, -0.5711054h, -0.09235345h, -0.20367791h, -0.23041399h, 0.16346097h, 0.007901888h, 0.12542121h, 0.16807431h, 0.09862575h, 0.16968751h, 0.28490388h, 0.40945014h, -0.22364445h, 0.14460565h) * max(s4, half4(0.0h));
    result += half4x4(0.27512726h, 0.14046481h, -0.17684339h, 0.102218024h, -0.10503195h, 0.3080809h, 0.03681373h, 0.2668656h, -0.093752496h, -0.07476867h, 0.19900662h, 0.06028286h, -0.19815882h, -0.0584525h, 0.027984729h, -0.02143819h) * max(s5, half4(0.0h));
    result += half4x4(-0.16829525h, -0.06818115h, 0.0006509334h, 0.01163159h, 0.18918815h, -0.10731989h, -0.008126929h, -0.47991323h, -0.11022971h, 0.19150843h, 0.05272113h, -0.34417602h, 0.022882428h, 0.1774031h, 0.062597334h, -0.09915319h) * max(s6, half4(0.0h));
    result += half4x4(0.32131585h, 0.05668815h, -0.34203658h, 0.05542482h, -0.008077225h, 0.009148517h, 0.10953332h, -0.050969962h, 0.09904077h, 0.46938205h, -0.5148919h, -0.22275375h, -0.10536104h, -0.23662373h, 0.002147416h, -0.14256701h) * max(s7, half4(0.0h));
    result += half4x4(-0.19335353h, -0.103732094h, 0.17156832h, 0.0059756916h, -0.118641876h, 0.14529023h, -0.18662338h, 0.0447326h, 0.026719248h, 0.042491894h, 0.026437795h, 0.05601309h, 0.08645617h, 0.08365193h, -0.039582565h, 0.16612953h) * max(s8, half4(0.0h));
    result += half4x4(-0.014315469h, 0.012588422h, 0.037587024h, 0.08707526h, -0.08064868h, -0.28149533h, 0.27326405h, 0.21468583h, -0.04278333h, 0.29369017h, 0.18653142h, 0.035729136h, 0.079363555h, 0.30725953h, 0.0147137h, 0.08527481h) * max(-s0, half4(0.0h));
    result += half4x4(0.06659263h, 0.03452449h, -0.33752796h, 0.0066543026h, 0.48697233h, 0.019602561h, -0.32033685h, -0.20538871h, 0.3089118h, 0.4315903h, -0.13524854h, -0.10791581h, 0.3315688h, 0.13135147h, -0.26904663h, 0.142365h) * max(-s1, half4(0.0h));
    result += half4x4(0.13619833h, 0.045271892h, -0.029841429h, 0.010704955h, -0.29257727h, -0.10563375h, 0.35345638h, -0.06734038h, -0.043791633h, -0.0056891907h, -0.078411415h, 0.075443126h, -0.05746597h, -0.19959894h, -0.12797245h, 0.18837726h) * max(-s2, half4(0.0h));
    result += half4x4(0.25673476h, 0.120482095h, -0.23827696h, -0.13557845h, 0.300447h, -0.3008584h, -0.13834439h, 0.5459493h, -0.26155484h, 0.06905137h, 0.16247983h, 0.039960653h, -0.023218757h, 0.07977591h, -0.11354706h, -0.25831422h) * max(-s3, half4(0.0h));
    result += half4x4(0.0842605h, 0.282916h, 0.14062001h, 0.06356874h, 0.55912817h, 0.1743876h, -0.30324093h, 0.052068707h, -0.20756413h, 0.27321506h, -0.26560605h, -0.27695876h, -0.3927334h, -0.5439608h, 0.39293098h, -0.001130203h) * max(-s4, half4(0.0h));
    result += half4x4(-0.021890296h, -0.12703396h, 0.06660714h, -0.03164527h, 0.0018722567h, -0.26552317h, 0.06978973h, -0.24030049h, 0.46008193h, 0.5595346h, 0.081981994h, -0.038414747h, -0.010446991h, -0.56102365h, -0.079274766h, -0.01851302h) * max(-s5, half4(0.0h));
    result += half4x4(0.052988984h, 0.030581746h, -0.06868741h, 0.21545182h, -0.5706256h, -0.0034910638h, 0.48361364h, 0.9020033h, -0.02242781h, -0.13256042h, 0.08997955h, 0.21001706h, -0.059571438h, -0.040119104h, -0.05029196h, -0.127414h) * max(-s6, half4(0.0h));
    result += half4x4(-0.08275339h, -0.05999088h, 0.11068767h, 0.014646892h, -0.041986465h, 0.1028236h, -0.17218924h, 0.026559748h, -0.17412743h, -0.38364175h, 0.17410514h, 0.13038695h, 0.23155633h, 0.2655843h, 0.045085523h, 0.13005458h) * max(-s7, half4(0.0h));
    result += half4x4(-0.013383197h, -0.064526096h, 0.049046878h, 0.015992291h, 0.123987064h, 0.0104690585h, 0.07065378h, -0.009824511h, -0.036109775h, 0.13384768h, 0.29676288h, -0.39475223h, -0.009368096h, -0.05666906h, -0.09132696h, -0.082638375h) * max(-s8, half4(0.0h));
    result += half4(-0.106538564h, -0.065693766h, -0.03790106h, 0.04776706h);
    outTex.write(result, gid);
}

// Anime4K-v4.0-Restore-CNN-Soft-(S)-Conv-4x3x3x8
kernel void anime4k_restore_s_2(
    texture2d<half, access::sample> conv_1 [[texture(0)]],
    texture2d<half, access::write> outTex [[texture(1)]],
    uint2 gid [[thread_position_in_grid]]
) {
    const float2 pos = pixelCenter(outTex, gid);
    const float2 d = 1.0f / textureSize(conv_1);
    const half4 s0 = conv_1.sample(linearClamp, pos + d * float2(-1.0f, -1.0f));
    const half4 s1 = conv_1.sample(linearClamp, pos + d * float2(-1.0f, 0.0f));
    const half4 s2 = conv_1.sample(linearClamp, pos + d * float2(-1.0f, 1.0f));
    const half4 s3 = conv_1.sample(linearClamp, pos + d * float2(0.0f, -1.0f));
    const half4 s4 = conv_1.sample(linearClamp, pos);
    const half4 s5 = conv_1.sample(linearClamp, pos + d * float2(0.0f, 1.0f));
    const half4 s6 = conv_1.sample(linearClamp, pos + d * float2(1.0f, -1.0f));
    const half4 s7 = conv_1.sample(linearClamp, pos + d * float2(1.0f, 0.0f));
    const half4 s8 = conv_1.sample(linearClamp, pos + d * float2(1.0f, 1.0f));
    half4 result = half4x4(0.024004154h, -0.26474997h, -0.5256586h, 0.051624652h, -0.16621786h, 0.2964122h, 0.6044247h, -0.14335106h, 0.17002718h, -0.2679876h, -0.30162668h, 0.1273794h, -0.17601459h, -0.1782376h, 0.104725115h, -0.16351137h) * max(s0, half4(0.0h));
    result += half4x4(-0.121676154h, 0.047741555h, -0.06738679h, -0.056402843h, 0.004424971h, -0.35099635h, -0.073440626h, 0.039784692h, 0.15204315h, -0.1165704h, 0.11231046h, -0.27369732h, 0.33737272h, -0.11880767h, 0.09637475h, -0.14709689h) * max(s1, half4(0.0h));
    result += half4x4(-0.017987821h, -0.08798823h, -0.062515825h, -0.046803873h, -0.05871703h, 0.27013004h, 0.19397618h, -0.052147817h, 0.003271283h, -0.0029015478h, -0.07390092h, -0.09348337h, -0.1574738h, 0.06750957h, -0.07661155h, 0.054327156h) * max(s2, half4(0.0h));
    result += half4x4(-0.15215784h, -0.72508365h, -0.3202069h, 0.20295432h, -0.19125701h, 0.021401431h, -0.051837035h, -0.025939213h, 0.25565025h, -0.12872623h, 0.13169816h, 0.27377388h, -0.008718429h, -0.05864064h, 0.028844763h, 0.1144993h) * max(s3, half4(0.0h));
    result += half4x4(-0.30012092h, -0.1322455h, -0.11868545h, 0.09857058h, 0.082795605h, -0.075334676h, -0.3752773h, -0.02918163h, -0.67764h, -0.38598236h, -0.21023573h, 0.38274166h, -0.07398165h, -0.07213789h, -0.28427607h, 0.1266569h) * max(s4, half4(0.0h));
    result += half4x4(-0.37507388h, 0.18809201h, -0.21982779h, 0.27208912h, 0.022066567h, -0.27627763h, 0.12345216h, -0.30041683h, 0.017002959h, -0.091398515h, -0.25207692h, -0.29253414h, -0.08231422h, -0.14665812h, -0.07868529h, -0.24562219h) * max(s5, half4(0.0h));
    result += half4x4(0.08686712h, 0.080837384h, 0.20736577h, 0.008233064h, 0.14957365h, 0.21801959h, -0.04870689h, 0.42149112h, 0.27255878h, 0.33320278h, -0.08467146h, 0.10381615h, 0.055278245h, 0.085710146h, 0.009097151h, 0.29092705h) * max(s6, half4(0.0h));
    result += half4x4(0.0012207404h, -0.023874281h, -0.027035477h, 0.005157451h, 0.19330226h, 0.33711615h, -0.16495204h, 0.549021h, 0.44879642h, 0.1978837h, -0.20492741h, 0.28099406h, 0.2631811h, 0.40786585h, -0.055340275h, 0.2575511h) * max(s7, half4(0.0h));
    result += half4x4(0.29127392h, -0.06287165h, 0.12715077h, 0.14784902h, -0.3183704h, 0.42057636h, -0.11483724h, -0.3019506h, 0.010730576h, 0.29091576h, -0.046116166h, -0.23528357h, -0.0037143505h, 0.1191774h, -0.06084074h, 0.011641706h) * max(s8, half4(0.0h));
    result += half4x4(-0.2579205h, 0.036545023h, 0.11691888h, 0.04996418h, 0.21318026h, 0.21370813h, -0.14114271h, 0.031217605h, -0.06979331h, -0.0690704h, 0.04618086h, 0.025164584h, -0.10994228h, 0.109930746h, 0.103678934h, 0.12193115h) * max(-s0, half4(0.0h));
    result += half4x4(-0.19843774h, -0.11237926h, 0.007291354h, 0.16480611h, -0.15669724h, 0.46283355h, 0.077065215h, 0.112273656h, 0.17143534h, -0.19934891h, -0.25481275h, 0.034591813h, -0.27032652h, -0.2702769h, 0.04816228h, -0.031614583h) * max(-s1, half4(0.0h));
    result += half4x4(-0.16307239h, -0.11295217h, 0.05861256h, 0.14225823h, -0.015648091h, 0.11741865h, 0.113366075h, 0.023935538h, 0.19560932h, -0.10553561h, -0.042583376h, -0.048160724h, -0.3116519h, 0.13957061h, -0.0044852323h, -0.015472912h) * max(-s2, half4(0.0h));
    result += half4x4(-0.15629178h, 0.06463271h, -0.13176678h, 0.025518289h, -0.021733627h, 0.22236359h, 0.019508492h, -0.11629477h, 0.10801276h, -0.021957984h, -0.11272639h, -0.03615053h, -0.121420704h, 0.2520835h, 0.043395765h, 0.1699031h) * max(-s3, half4(0.0h));
    result += half4x4(0.2886654h, 0.21755892h, 0.21757497h, 0.08442575h, -0.109903164h, -0.67295986h, 0.22886126h, -0.027185453h, 0.3761606h, 0.23199768h, 0.05908783h, -0.1496158h, 0.10832971h, -0.3530352h, 0.20234483h, -0.07615918h) * max(-s4, half4(0.0h));
    result += half4x4(0.11043024h, 0.18943349h, 0.42394367h, 0.029350199h, -0.15085667h, 0.020204183h, -0.081609115h, 0.07907012h, 0.33805525h, 0.0066280114h, 0.0018284445h, 0.022983696h, 0.004984607h, 0.0429299h, -0.14568979h, -0.29143327h) * max(-s5, half4(0.0h));
    result += half4x4(-0.16376027h, -0.20387048h, 0.06522074h, 0.17484841h, -0.13885716h, -0.04380927h, -0.03535832h, -0.16978237h, -0.004799155h, -0.25407305h, -0.039976966h, -0.011992087h, -0.22535577h, -0.09583549h, 0.0334331h, 0.016292758h) * max(-s6, half4(0.0h));
    result += half4x4(-0.38688713h, -0.20232083h, 0.23887886h, -0.10438324h, -0.24170811h, -0.074868314h, 0.03977399h, -0.22810821h, -0.08257971h, -0.11902456h, 0.106009185h, -0.078289054h, -0.11932821h, 0.024207884h, 0.10070917h, 0.79348284h) * max(-s7, half4(0.0h));
    result += half4x4(-0.4018743h, 0.050456528h, 0.035341598h, -0.03788609h, 0.12964934h, -0.44461823h, 0.029031694h, 0.29604837h, -0.102386944h, -0.13805065h, 0.0055692918h, 0.14659804h, -0.22499937h, 0.14680648h, -0.3443954h, -0.06994176h) * max(-s8, half4(0.0h));
    result += half4(-0.0063428865h, 0.0057986965h, -0.12526293h, -0.059240736h);
    outTex.write(result, gid);
}

// Anime4K-v4.0-Restore-CNN-Soft-(S)-Conv-3x3x3x8
kernel void anime4k_restore_s_3(
    texture2d<half, access::sample> mainTex [[texture(0)]],
    texture2d<half, access::sample> conv_2 [[texture(1)]],
    texture2d<half, access::write> outTex [[texture(2)]],
    uint2 gid [[thread_position_in_grid]]
) {
    const float2 pos = pixelCenter(outTex, gid);
    const float2 d = 1.0f / textureSize(conv_2);
    const half4 s0 = conv_2.sample(linearClamp, pos + d * float2(-1.0f, -1.0f));
    const half4 s1 = conv_2.sample(linearClamp, pos + d * float2(-1.0f, 0.0f));
    const half4 s2 = conv_2.sample(linearClamp, pos + d * float2(-1.0f, 1.0f));
    const half4 s3 = conv_2.sample(linearClamp, pos + d * float2(0.0f, -1.0f));
    const half4 s4 = conv_2.sample(linearClamp, pos);
    const half4 s5 = conv_2.sample(linearClamp, pos + d * float2(0.0f, 1.0f));
    const half4 s6 = conv_2.sample(linearClamp, pos + d * float2(1.0f, -1.0f));
    const half4 s7 = conv_2.sample(linearClamp, pos + d * float2(1.0f, 0.0f));
    const half4 s8 = conv_2.sample(linearClamp, pos + d * float2(1.0f, 1.0f));
    half4 result = half4x4(0.08631539h, 0.09499331h, 0.065609254h, 0.0h, -0.023760278h, -0.027293118h, -0.022839671h, 0.0h, -0.012447854h, -0.008565141h, -0.012041815h, 0.0h, -0.033292875h, -0.031266093h, -0.02874347h, 0.0h) * max(s0, half4(0.0h));
    result += half4x4(0.08709062h, 0.09760889h, 0.08988583h, 0.0h, -0.09099671h, -0.102120616h, -0.098076016h, 0.0h, 0.057814583h, 0.06999608h, 0.05961344h, 0.0h, 0.12246188h, 0.1319784h, 0.12254915h, 0.0h) * max(s1, half4(0.0h));
    result += half4x4(0.07694916h, 0.0822054h, 0.07549296h, 0.0h, -0.046808865h, -0.051509347h, -0.035890795h, 0.0h, 0.01599848h, 0.014677793h, 0.0086143715h, 0.0h, 0.033142705h, 0.0426565h, 0.035911378h, 0.0h) * max(s2, half4(0.0h));
    result += half4x4(-0.0008269902h, 0.0009082343h, 0.014101725h, 0.0h, 0.0006387551h, 0.005079344h, -0.013034868h, 0.0h, 0.013909732h, 0.011026747h, 0.012485332h, 0.0h, 0.027028518h, 0.022164145h, 0.03183532h, 0.0h) * max(s3, half4(0.0h));
    result += half4x4(-0.33575395h, -0.36700967h, -0.34140685h, 0.0h, 0.35850254h, 0.37535715h, 0.34613726h, 0.0h, -0.12680013h, -0.1256115h, -0.112494245h, 0.0h, -0.061541136h, -0.059120018h, -0.06552594h, 0.0h) * max(s4, half4(0.0h));
    result += half4x4(-0.047570463h, -0.050335366h, -0.04665491h, 0.0h, -0.110970475h, -0.12363716h, -0.11072252h, 0.0h, 0.041563414h, 0.059771337h, 0.045290247h, 0.0h, -0.17999935h, -0.19700716h, -0.17459513h, 0.0h) * max(s5, half4(0.0h));
    result += half4x4(0.078488424h, 0.07483357h, 0.08347933h, 0.0h, -0.0063715233h, 0.00035415235h, -0.010886946h, 0.0h, 0.031237155h, 0.02512343h, 0.034399323h, 0.0h, -0.023146842h, -0.026732154h, -0.027644241h, 0.0h) * max(s6, half4(0.0h));
    result += half4x4(-0.05906883h, -0.06784104h, -0.04506148h, 0.0h, -0.003939601h, -0.0011749315h, -0.006256036h, 0.0h, -0.1662408h, -0.16871658h, -0.16598499h, 0.0h, 0.051277652h, 0.04837499h, 0.05120855h, 0.0h) * max(s7, half4(0.0h));
    result += half4x4(0.08158806h, 0.08674548h, 0.07437206h, 0.0h, -0.05765347h, -0.06196418h, -0.057311118h, 0.0h, 0.26747537h, 0.2668808h, 0.2389857h, 0.0h, -0.010376844h, -0.01690028h, -0.008414153h, 0.0h) * max(s8, half4(0.0h));
    result += half4x4(0.030539425h, 0.02415435h, 0.039969034h, 0.0h, 0.006491679h, 0.014436586h, 0.005435709h, 0.0h, -0.0058292216h, -0.013982021h, -0.011243379h, 0.0h, 0.025942149h, 0.015361476h, 0.019134998h, 0.0h) * max(-s0, half4(0.0h));
    result += half4x4(-0.06322247h, -0.07146787h, -0.06673042h, 0.0h, 0.028702464h, 0.039047733h, 0.039646607h, 0.0h, -0.072553575h, -0.08046175h, -0.07027197h, 0.0h, -0.1447189h, -0.1539398h, -0.1466465h, 0.0h) * max(-s1, half4(0.0h));
    result += half4x4(-0.046430312h, -0.054549117h, -0.048076343h, 0.0h, 0.032971155h, 0.02980819h, 0.029172963h, 0.0h, -0.017612953h, -0.015100736h, -0.01202649h, 0.0h, -0.026717246h, -0.028401854h, -0.034548033h, 0.0h) * max(-s2, half4(0.0h));
    result += half4x4(-0.0020459262h, -0.0008748501h, -0.012601956h, 0.0h, 0.0054226154h, 0.008867029h, 0.018921215h, 0.0h, -0.0021330053h, -0.0036601655h, -0.0022091097h, 0.0h, -0.08636891h, -0.10203159h, -0.09741449h, 0.0h) * max(-s3, half4(0.0h));
    result += half4x4(0.07306159h, 0.08245483h, 0.06548199h, 0.0h, -0.1933229h, -0.20326294h, -0.19189309h, 0.0h, 0.107496604h, 0.11584994h, 0.10907522h, 0.0h, 0.30877885h, 0.31297725h, 0.30890995h, 0.0h) * max(-s4, half4(0.0h));
    result += half4x4(0.03192904h, 0.035112645h, 0.033732817h, 0.0h, 0.074100636h, 0.08349646h, 0.06659352h, 0.0h, -0.1136165h, -0.12470947h, -0.11192198h, 0.0h, 0.14465587h, 0.16328491h, 0.13984151h, 0.0h) * max(-s5, half4(0.0h));
    result += half4x4(-0.05098033h, -0.053096622h, -0.05533725h, 0.0h, 0.0045651463h, -0.007682458h, 0.0026934785h, 0.0h, -0.021199327h, -0.016210148h, -0.030939564h, 0.0h, -0.031621892h, -0.046702545h, -0.02647333h, 0.0h) * max(-s6, half4(0.0h));
    result += half4x4(0.055801813h, 0.06430485h, 0.05052402h, 0.0h, 0.0241233h, 0.013879883h, 0.017344628h, 0.0h, 0.08707151h, 0.10031039h, 0.095042154h, 0.0h, -0.109053336h, -0.11414017h, -0.111838564h, 0.0h) * max(-s7, half4(0.0h));
    result += half4x4(0.030582374h, 0.03604719h, 0.040417343h, 0.0h, 0.038665913h, 0.036998056h, 0.030004544h, 0.0h, 0.09209076h, 0.10010001h, 0.08389406h, 0.0h, -0.014655714h, -0.0074866647h, -0.012227013h, 0.0h) * max(-s8, half4(0.0h));
    result += half4(-0.008303841h, -0.008251826h, -0.0069884053h, 0.0h);
    result += mainTex.sample(linearClamp, pos);
    outTex.write(result, gid);
}

// Anime4K-v3.2-Upscale-CNN-x2-(M)-Conv-4x3x3x3
kernel void anime4k_upscale_m_0(
    texture2d<half, access::sample> mainTex [[texture(0)]],
    texture2d<half, access::write> outTex [[texture(1)]],
    uint2 gid [[thread_position_in_grid]]
) {
    const float2 pos = pixelCenter(outTex, gid);
    const float2 d = 1.0f / textureSize(mainTex);
    const half4 s0 = mainTex.sample(linearClamp, pos + d * float2(-1.0f, -1.0f));
    const half4 s1 = mainTex.sample(linearClamp, pos + d * float2(-1.0f, 0.0f));
    const half4 s2 = mainTex.sample(linearClamp, pos + d * float2(-1.0f, 1.0f));
    const half4 s3 = mainTex.sample(linearClamp, pos + d * float2(0.0f, -1.0f));
    const half4 s4 = mainTex.sample(linearClamp, pos);
    const half4 s5 = mainTex.sample(linearClamp, pos + d * float2(0.0f, 1.0f));
    const half4 s6 = mainTex.sample(linearClamp, pos + d * float2(1.0f, -1.0f));
    const half4 s7 = mainTex.sample(linearClamp, pos + d * float2(1.0f, 0.0f));
    const half4 s8 = mainTex.sample(linearClamp, pos + d * float2(1.0f, 1.0f));
    half4 result = half4x4(-0.010995803h, 0.077095956h, -0.043992598h, 0.06048717h, 0.1164834h, -0.11689607h, 0.072985925h, -0.078805886h, 0.01182932h, 0.054985743h, -0.09018186h, 0.044907484h, 0.0h, 0.0h, 0.0h, 0.0h) * s0;
    result += half4x4(0.1813623h, -0.14752422h, 0.025720436h, -0.17639883h, 0.15697388h, 0.10445984h, -0.1843076h, 0.5264643h, 0.047516696h, -0.097305484h, 0.09740847h, -0.29619336h, 0.0h, 0.0h, 0.0h, 0.0h) * s1;
    result += half4x4(-0.014534763h, 0.09486465h, 0.046173926h, 0.039391946h, 0.09609376h, -0.060574662h, 0.042200956h, -0.3269777h, 0.051006425h, 0.059818447h, 0.04366627h, 0.17699827h, 0.0h, 0.0h, 0.0h, 0.0h) * s2;
    result += half4x4(0.04268535h, -0.08152529h, 0.10577459h, -0.036936995h, -0.051562306h, 0.054872766h, 0.09194519h, 0.0025066638h, -0.01073954h, 0.00064474024h, 0.10038221h, 0.02131141h, 0.0h, 0.0h, 0.0h, 0.0h) * s3;
    result += half4x4(-0.51751363h, -0.40028602h, 0.3469574h, 0.5933738h, -0.91357684h, -0.67692596h, 0.57815677h, 0.39809322h, -0.16341521h, -0.27169713h, 0.12232366h, 0.4318641h, 0.0h, 0.0h, 0.0h, 0.0h) * s4;
    result += half4x4(0.12601124h, -0.06263236h, -0.45907676h, -0.41514075h, 0.3330334h, -0.1929565h, -0.6333532h, -0.6552794h, -0.045809917h, 0.046351526h, -0.26173338h, -0.30252662h, 0.0h, 0.0h, 0.0h, 0.0h) * s5;
    result += half4x4(0.0030332592h, 0.012103107h, 0.010537323h, -0.02038607h, 0.095558085h, 0.097704545h, 0.083433494h, 0.026790185h, 0.01943357h, -0.061712462h, -0.00015703632h, -0.032268334h, 0.0h, 0.0h, 0.0h, 0.0h) * s6;
    result += half4x4(0.016870102h, 0.5215812h, -0.11525501h, 0.027527615h, -0.09045733h, 0.61310345h, -0.1575268h, 0.1905386h, 0.020172214h, 0.3503187h, -0.08209157h, -0.051328037h, 0.0h, 0.0h, 0.0h, 0.0h) * s7;
    result += half4x4(0.005494087h, -0.010656317h, 0.07682753h, -0.08116042h, -0.03934524h, 0.16589017h, 0.101483546h, -0.066603065h, 0.03494657h, -0.07885597h, 0.074227594h, 0.0016264897h, 0.0h, 0.0h, 0.0h, 0.0h) * s8;
    result += half4(0.014463938h, -0.0031906287h, 0.007015422h, -0.003888468h);
    outTex.write(result, gid);
}

// Anime4K-v3.2-Upscale-CNN-x2-(M)-Conv-4x3x3x8
kernel void anime4k_upscale_m_1(
    texture2d<half, access::sample> conv [[texture(0)]],
    texture2d<half, access::write> outTex [[texture(1)]],
    uint2 gid [[thread_position_in_grid]]
) {
    const float2 pos = pixelCenter(outTex, gid);
    const float2 d = 1.0f / textureSize(conv);
    const half4 s0 = conv.sample(linearClamp, pos + d * float2(-1.0f, -1.0f));
    const half4 s1 = conv.sample(linearClamp, pos + d * float2(-1.0f, 0.0f));
    const half4 s2 = conv.sample(linearClamp, pos + d * float2(-1.0f, 1.0f));
    const half4 s3 = conv.sample(linearClamp, pos + d * float2(0.0f, -1.0f));
    const half4 s4 = conv.sample(linearClamp, pos);
    const half4 s5 = conv.sample(linearClamp, pos + d * float2(0.0f, 1.0f));
    const half4 s6 = conv.sample(linearClamp, pos + d * float2(1.0f, -1.0f));
    const half4 s7 = conv.sample(linearClamp, pos + d * float2(1.0f, 0.0f));
    const half4 s8 = conv.sample(linearClamp, pos + d * float2(1.0f, 1.0f));
    half4 result = half4x4(-0.08532478h, -0.14302494h, -0.017921071h, -0.0032664281h, -0.09841952h, 0.024187077h, 0.10701477h, 0.14110753h, -0.05714981h, -0.10897174h, 0.073803626h, 0.103992954h, 0.07914382h, 0.032193683h, -0.18346278h, -0.09723936h) * max(s0, half4(0.0h));
    result += half4x4(-0.034482613h, -0.10742312h, -0.047286414h, -0.08641124h, -0.33896688h, -0.036533825h, -0.48337597h, 0.034040943h, -0.13598205h, -0.080917805h, 0.08540263h, -0.012667689h, -0.009171425h, -0.120026454h, -0.20536867h, -0.032149274h) * max(s1, half4(0.0h));
    result += half4x4(0.18687321h, 0.066278316h, 0.024327392h, 0.08816582h, -0.08017908h, 0.09488853h, 0.26018232h, -0.101504356h, 0.17487666h, 0.31057635h, 0.14785016h, -0.09622089h, -0.07537452h, -0.13844088h, -0.05810814h, 0.09907489h) * max(s2, half4(0.0h));
    result += half4x4(-0.04183032h, 0.15207712h, 0.005002397h, 0.32277516h, -0.16169126h, -0.119836345h, -0.04068436h, -0.096728764h, 0.11943901h, 0.1789597h, -0.20412198h, 0.19009817h, 0.36630696h, 0.06946421h, -0.5254373h, -0.11896399h) * max(s3, half4(0.0h));
    result += half4x4(-0.31916487h, -0.98911583h, 1.0728644h, -0.39280394h, 0.33458877h, -0.17325239h, -0.645045h, -0.28524077h, -0.14512783h, 0.24996442h, -0.09837877h, 0.05468934h, 0.31559715h, -0.020504637h, -0.026724018h, 0.24507573h) * max(s4, half4(0.0h));
    result += half4x4(-0.23759829h, -0.08530173h, -0.16665787h, -0.22463752h, 0.109896734h, 0.13446991h, -0.049552456h, -0.02385489h, -0.01245375h, 0.3833208h, 0.05758832h, 0.1528937h, 0.0501858h, -0.19651426h, 0.0076587177h, -0.03297025h) * max(s5, half4(0.0h));
    result += half4x4(0.14554465h, -0.01826686h, 0.10284085h, -0.19152659h, -0.017585073h, -0.05511482h, 0.06362406h, 0.023924058h, -0.0018977845h, -0.103172876h, 0.03287086h, -0.20085956h, 0.36062446h, 0.10749464h, -0.20984372h, 0.018256644h) * max(s6, half4(0.0h));
    result += half4x4(-0.005534592h, 0.3709197h, -0.18287498h, 0.1720451h, 0.030155553h, -0.023265475h, 0.0058617783h, -0.031765483h, 0.037328955h, -0.2730994h, 0.35090837h, -0.3269043h, -0.028477207h, 0.32756507h, -0.15989502h, 0.12158258h) * max(s7, half4(0.0h));
    result += half4x4(0.10873739h, 0.19583772h, 0.060394943h, 0.09410379h, -0.04739245h, 0.026561242h, 0.022990001h, 0.1093272h, -0.01071349h, -0.022938967h, -0.046423864h, 0.2385325h, -0.0319821h, 0.046962265h, 0.09081178h, -0.11001857h) * max(s8, half4(0.0h));
    result += half4x4(0.13012704h, 0.112289295h, 0.030790284h, -0.050499484h, 0.11784853h, 0.08107028h, -0.07556717h, -0.15643h, 0.015249331h, 0.015299608h, 0.07748125h, 0.054485757h, 0.044857923h, 0.12161275h, -0.048292994h, -0.033995003h) * max(-s0, half4(0.0h));
    result += half4x4(0.12931514h, 0.15114146h, 0.070513315h, 0.11246343h, 0.4142387h, 0.213479h, -0.5439916h, 0.07776645h, 0.13109331h, 0.2021147h, 0.25932786h, -0.22157331h, 0.02377734h, -0.014970623h, -0.1943276h, 0.18440372h) * max(-s1, half4(0.0h));
    result += half4x4(-0.22365458h, -0.19829084h, -0.06881161h, -0.06468993h, 0.17202774h, 0.0048758537h, -0.09235021h, 0.18941896h, 0.064125344h, -0.09067088h, 0.09748182h, 0.13561936h, -0.05876288h, -0.0122420965h, -0.054380875h, -0.17743628h) * max(-s2, half4(0.0h));
    result += half4x4(0.18582906h, -0.09263032h, -0.08210888h, -0.20515606h, 0.11484005h, 0.08557595h, 0.0009253741h, -0.051202174h, -0.18535301h, -0.1529345h, -0.13092944h, 0.03770747h, -0.020947013h, 0.19187425h, -0.15494856h, -0.048979875h) * max(-s3, half4(0.0h));
    result += half4x4(-0.38131633h, 0.4278787h, 0.19763695h, 0.27655518h, -0.08711912h, 0.07374453h, -0.064803004h, 0.5983854h, 0.2361923h, -0.057221692h, -0.37138999h, -0.24259573h, 0.13890724h, 0.25706333h, -0.54021406h, 0.08095518h) * max(-s4, half4(0.0h));
    result += half4x4(0.0991328h, -0.022651536h, -0.029148921h, -0.009812537h, -0.09523686h, -0.15704902h, 0.052389514h, 0.21561539h, 0.1950314h, -0.08572602h, 0.0016523858h, 0.14125621h, -0.030999828h, 0.12009709h, 0.0373512h, -0.105043754h) * max(-s5, half4(0.0h));
    result += half4x4(-0.11251988h, 0.12106985h, 0.011923068h, 0.3662747h, 0.004800994h, 0.017972551h, 0.004761366h, -0.07934206h, -0.13755941h, -0.022852683h, 0.1502225h, 0.009758547h, -0.16964264h, 0.00984782h, 0.07855833h, 0.035730787h) * max(-s6, half4(0.0h));
    result += half4x4(0.01964957h, -0.27226487h, 0.033933397h, -0.117632054h, -0.009058229h, 0.047830686h, -0.01125145h, 0.136628h, 0.0056388285h, 0.3028781h, -0.12286517h, 0.23498532h, -0.009319075h, -0.444048h, 0.16174883h, -0.06367683h) * max(-s7, half4(0.0h));
    result += half4x4(0.02343933h, -0.010915871h, -0.058680378h, -0.21886891h, -0.010750894h, -0.06671997h, 0.0602906h, -0.07903071h, 0.066891186h, 0.06650588h, 0.14362891h, -0.101870626h, 0.02264628h, -0.06940821h, -0.077616625h, 0.110911585h) * max(-s8, half4(0.0h));
    result += half4(0.032014452h, -0.020821465h, 0.0826416h, -0.002838458h);
    outTex.write(result, gid);
}

// Anime4K-v3.2-Upscale-CNN-x2-(M)-Conv-4x3x3x8
kernel void anime4k_upscale_m_2(
    texture2d<half, access::sample> conv_1 [[texture(0)]],
    texture2d<half, access::write> outTex [[texture(1)]],
    uint2 gid [[thread_position_in_grid]]
) {
    const float2 pos = pixelCenter(outTex, gid);
    const float2 d = 1.0f / textureSize(conv_1);
    const half4 s0 = conv_1.sample(linearClamp, pos + d * float2(-1.0f, -1.0f));
    const half4 s1 = conv_1.sample(linearClamp, pos + d * float2(-1.0f, 0.0f));
    const half4 s2 = conv_1.sample(linearClamp, pos + d * float2(-1.0f, 1.0f));
    const half4 s3 = conv_1.sample(linearClamp, pos + d * float2(0.0f, -1.0f));
    const half4 s4 = conv_1.sample(linearClamp, pos);
    const half4 s5 = conv_1.sample(linearClamp, pos + d * float2(0.0f, 1.0f));
    const half4 s6 = conv_1.sample(linearClamp, pos + d * float2(1.0f, -1.0f));
    const half4 s7 = conv_1.sample(linearClamp, pos + d * float2(1.0f, 0.0f));
    const half4 s8 = conv_1.sample(linearClamp, pos + d * float2(1.0f, 1.0f));
    half4 result = half4x4(-0.06963679h, -0.07560548h, -0.069522075h, 0.0038078027h, -0.08002613h, 0.13671301h, 0.084461786h, -0.039376218h, 0.19136548h, -0.123174496h, 0.26566333h, -0.16583005h, -0.18664864h, -0.023539122h, -0.21928434h, -0.026818147h) * max(s0, half4(0.0h));
    result += half4x4(0.16660932h, -0.18558703h, 0.37230486h, 0.118128106h, -0.14098641h, 0.14659132h, -0.22217897h, 0.12952235h, -0.4139033h, -0.04308319h, 0.12885277h, -0.17986743h, -0.23556231h, -0.08351981h, -0.43240538h, 0.019033253h) * max(s1, half4(0.0h));
    result += half4x4(-0.18008037h, -0.04448665h, 0.011906908h, -0.023056917h, 0.18136618h, -0.04723555h, -0.0050158803h, -0.14823224h, -0.2105281h, 0.023047728h, -0.14040631h, -0.03178526h, -0.13477588h, -0.01820428h, 0.058358394h, 0.23792502h) * max(s2, half4(0.0h));
    result += half4x4(0.07363309h, -0.061728477h, 0.03573137h, -0.0050971056h, -0.012813505h, -0.17236637h, 0.1697835h, 0.055788577h, -0.22263195h, 0.10324512h, 0.58971673h, -0.4872246h, -0.1555681h, 0.032747746h, -0.096495196h, 0.070196226h) * max(s3, half4(0.0h));
    result += half4x4(0.14174286h, 0.099460006h, -0.088765986h, 0.58350676h, -0.025177564h, -0.46004987h, 0.37007022h, -0.11437029h, -0.5164534h, -0.60465246h, 0.38859612h, -0.32846406h, 0.050266482h, -0.20334712h, 0.18316261h, -0.19327633h) * max(s4, half4(0.0h));
    result += half4x4(-0.09377763h, -0.0012762006h, -0.028991895h, -0.26523829h, 0.20173682h, 0.037923716h, -0.03174243h, 0.07103378h, -0.10764164h, -0.30752546h, 0.20556998h, -0.1892279h, 0.08115748h, -0.023550175h, -0.07627362h, 0.11746628h) * max(s5, half4(0.0h));
    result += half4x4(-0.06998859h, -0.017997518h, 0.069938794h, -0.14943017h, -0.14179112h, 0.16643842h, -0.110231474h, 0.08895815h, -0.24074875h, 0.3277253h, -0.07435203h, -0.23452802h, 0.039962552h, -0.07145652h, -0.022511544h, -0.04571222h) * max(s6, half4(0.0h));
    result += half4x4(-0.059785757h, -0.23771374h, -0.030571314h, 0.25222278h, 0.106601834h, 0.34398326h, 0.14511436h, -0.03867526h, -0.38982397h, -0.11944689h, 0.12997924h, -0.13079585h, 0.005729482h, 0.012653905h, -0.063693404h, 0.09632285h) * max(s7, half4(0.0h));
    result += half4x4(-0.04933823h, 0.0547175h, 0.050636575h, -0.10060694h, 0.1344485h, 0.19752938h, -0.100068115h, -0.028829506h, -0.14096203h, -0.079092234h, 0.092109434h, 0.011606209h, -0.04052607h, -0.008347507h, 0.06956573h, -0.028109524h) * max(s8, half4(0.0h));
    result += half4x4(0.21918017h, -0.11115073h, 0.2262453h, -0.06889667h, -0.11256312h, -0.07438075h, -0.088454485h, 0.13672407h, -0.06905764h, 0.08128395h, 0.016103368h, 0.050190717h, 0.09691516h, 0.05845721h, 0.4886816h, 0.041121427h) * max(-s0, half4(0.0h));
    result += half4x4(-0.3449472h, 0.09711974h, -0.13881907h, -0.018265123h, 0.27855873h, -0.07030004h, 0.29545054h, 0.37216932h, 0.08657718h, 0.099066615h, -0.10574013h, -0.17667885h, -0.14855732h, -0.11351448h, 0.66945946h, 0.11312157h) * max(-s1, half4(0.0h));
    result += half4x4(0.2526151h, -0.04594331h, -0.06606611h, 0.09104881h, 0.06857995h, -0.075284235h, -0.17664689h, 0.21578754h, 0.0696524h, 0.09142951h, 0.080997564h, -0.0682772h, -0.0011445724h, -0.11736295h, 0.2519232h, -0.101926275h) * max(-s2, half4(0.0h));
    result += half4x4(-0.12913518h, 0.058357026h, 0.195421h, -0.15651494h, 0.2877076h, 0.0033844314h, -0.07831594h, 0.052855384h, -0.031295884h, 0.03301088h, -0.18408822h, 0.06732994h, 0.23742151h, -0.12568143h, 0.22810535h, -0.11545694h) * max(-s3, half4(0.0h));
    result += half4x4(-0.49203303h, -0.22656603h, 0.1723193h, -0.51250046h, -0.09742038h, 0.758559h, -0.3387505h, -0.6193586h, 0.14136684h, 0.27679884h, -0.050113205h, 0.31041816h, -0.36475047h, -0.48746544h, 0.3233227h, 0.4579754h) * max(-s4, half4(0.0h));
    result += half4x4(0.46636763h, 0.1507748h, -0.2581362h, 0.15413165h, -0.17160143h, 0.14256273h, -0.074575804h, -0.099299066h, -0.0017214464h, 0.13778336h, -0.07378213h, -0.15489665h, -0.10533715h, -0.0011083825h, 0.39584312h, 0.0023906573h) * max(-s5, half4(0.0h));
    result += half4x4(0.026959421h, -0.06391859h, 0.0034752619h, 0.14521928h, -0.0010877338h, -0.032619733h, 0.005375293h, -0.018952755h, 0.03381545h, -0.007652831h, 0.034141563h, 0.046016496h, 0.11219674h, 0.030913852h, 0.077403754h, 0.17192438h) * max(-s6, half4(0.0h));
    result += half4x4(0.040326044h, 0.17290725h, -0.1220239h, -0.09594783h, -0.025229257h, 0.17913155h, -0.26623353h, -0.033396784h, -0.03075146h, 0.009143897h, -0.0136083895h, -0.13886899h, 0.075683735h, -0.11584183h, 0.22182357h, 0.19350322h) * max(-s7, half4(0.0h));
    result += half4x4(0.15726025h, -0.10215694h, -0.060057458h, 0.26487043h, -0.04075552h, -0.016496127h, 0.0015382086h, 0.108562306h, 0.026795091h, 0.0441233h, -0.08754318h, -0.0460157h, 0.048422016h, 0.14107347h, 0.07986661h, 0.1047697h) * max(-s8, half4(0.0h));
    result += half4(0.0766796h, 0.08115133h, -0.05703058h, 0.14025708h);
    outTex.write(result, gid);
}

// Anime4K-v3.2-Upscale-CNN-x2-(M)-Conv-4x3x3x8
kernel void anime4k_upscale_m_3(
    texture2d<half, access::sample> conv_2 [[texture(0)]],
    texture2d<half, access::write> outTex [[texture(1)]],
    uint2 gid [[thread_position_in_grid]]
) {
    const float2 pos = pixelCenter(outTex, gid);
    const float2 d = 1.0f / textureSize(conv_2);
    const half4 s0 = conv_2.sample(linearClamp, pos + d * float2(-1.0f, -1.0f));
    const half4 s1 = conv_2.sample(linearClamp, pos + d * float2(-1.0f, 0.0f));
    const half4 s2 = conv_2.sample(linearClamp, pos + d * float2(-1.0f, 1.0f));
    const half4 s3 = conv_2.sample(linearClamp, pos + d * float2(0.0f, -1.0f));
    const half4 s4 = conv_2.sample(linearClamp, pos);
    const half4 s5 = conv_2.sample(linearClamp, pos + d * float2(0.0f, 1.0f));
    const half4 s6 = conv_2.sample(linearClamp, pos + d * float2(1.0f, -1.0f));
    const half4 s7 = conv_2.sample(linearClamp, pos + d * float2(1.0f, 0.0f));
    const half4 s8 = conv_2.sample(linearClamp, pos + d * float2(1.0f, 1.0f));
    half4 result = half4x4(-0.18038331h, 0.21830973h, -0.10019419h, -0.022745568h, -0.14944611h, -0.15669158h, 0.46361133h, -0.07289843h, 0.02976627h, -0.09000817h, 0.113060996h, 0.05635241h, 0.012762965h, -0.022688959h, 0.01629751h, 0.061114635h) * max(s0, half4(0.0h));
    result += half4x4(0.024338024h, -0.10004009h, -0.13709056h, -0.0851965h, 0.23927099h, -0.024349794h, -0.16574804h, 0.084686354h, -0.047885604h, 0.09688507h, -0.12733915h, 0.06980246h, 0.11480734h, 0.014669346h, -0.07505829h, 0.04676309h) * max(s1, half4(0.0h));
    result += half4x4(0.054203495h, 0.011881634h, -0.036115017h, -0.0686298h, -0.13682245h, -0.15678032h, 0.057050128h, -0.03368558h, 0.13011025h, 0.033391044h, -0.09841339h, -0.027057761h, -0.18701133h, 0.20852546h, -0.13660902h, 0.0005817616h) * max(s2, half4(0.0h));
    result += half4x4(-0.08077834h, 0.35952288h, -0.07647382h, -0.0033230998h, 0.13929126h, -0.09155619h, 0.14128102h, 0.16005981h, 0.18161216h, -0.09485738h, 0.0029118075h, 0.052682754h, 0.03242074h, 0.08299826h, 0.073796146h, -0.06446532h) * max(s3, half4(0.0h));
    result += half4x4(-0.36655015h, 0.4606936h, 0.19073649h, 0.31655258h, -0.006838053h, -0.579939h, 0.089126326h, -0.14021218h, -0.3437716h, 0.16714323h, 0.17705944h, -0.22418492h, -0.3883696h, -0.2302651h, 0.2581861h, 0.21983066h) * max(s4, half4(0.0h));
    result += half4x4(0.0992383h, -0.014257871h, -0.023896435h, 0.19868234h, 0.0408007h, 0.07995299h, 0.16102871h, -0.11668251h, 0.22458278h, -0.05587917h, 0.19373615h, -0.016202094h, -0.25106144h, 0.15634494h, 0.11624891h, -0.2930768h) * max(s5, half4(0.0h));
    result += half4x4(0.024616942h, 0.36248252h, -0.14779098h, -0.019894283h, -0.007111256h, 0.010641561h, -0.09541178h, 0.21236233h, 0.009501827h, 0.08132797h, -0.13983901h, 0.027207611h, 0.038444366h, -0.013995817h, -0.16242191h, 0.03294123h) * max(s6, half4(0.0h));
    result += half4x4(0.0131698875h, -0.18124102h, -0.13503514h, -0.06099072h, 0.07422735h, -0.20906176h, -0.049005672h, 0.08739405h, -0.031758767h, -0.1978915h, 0.23094437h, 0.54512614h, 0.21338555h, -0.011205669h, -0.23727885h, -0.29533875h) * max(s7, half4(0.0h));
    result += half4x4(-0.0010255767h, -0.07168225h, -0.033568826h, 0.22161655h, -0.087293416h, 0.11350447h, 0.13653576h, 0.061226424h, -0.13074352h, 0.058425818h, 0.038460605h, 0.2749964h, -0.012814839h, 0.085885845h, -0.038151987h, -0.17960808h) * max(s8, half4(0.0h));
    result += half4x4(0.19728905h, -0.040724937h, -0.18270236h, 0.046735186h, 0.03507326h, 0.119867206h, -0.12691991h, 0.18119748h, -0.052895024h, 0.11348764h, -0.043787055h, 0.004703516h, 0.006752757h, -0.06939761h, -0.009801806h, -0.075640485h) * max(-s0, half4(0.0h));
    result += half4x4(0.051735226h, 0.1732299h, -0.10672899h, 0.0320877h, -0.4913656h, 0.2102274h, 0.43920282h, 0.059108034h, 0.08349019h, -0.16517872h, 0.15436842h, -0.1075667h, 0.022741623h, -0.26693836h, 0.3645307h, 0.017874828h) * max(-s1, half4(0.0h));
    result += half4x4(0.034464058h, 0.014929155h, 0.054227423h, 0.14167373h, -0.0023630706h, -0.08904212h, 0.11918041h, -0.034539603h, 0.06048089h, -0.06807333h, 0.14447778h, 0.035260547h, 0.09979546h, -0.1924939h, 0.14596114h, -0.12069667h) * max(-s2, half4(0.0h));
    result += half4x4(-0.04427228h, -0.23673469h, 0.010357103h, -0.2907043h, -0.06845721h, -0.078984015h, 0.06867713h, -0.058163825h, -0.12154615h, 0.08430951h, 0.1922373h, 0.030108064h, -0.43081748h, -0.38715646h, -0.022240646h, -0.15403675h) * max(-s3, half4(0.0h));
    result += half4x4(0.46885306h, -0.33421394h, -0.6695223h, -0.41841158h, 0.30317923h, 0.24244753h, -0.1047785h, -0.18656285h, 0.06261881h, -0.4405616h, 0.24233986h, 0.40070608h, 0.81440526h, 0.11305212h, -0.8826317h, -0.023478031h) * max(-s4, half4(0.0h));
    result += half4x4(-0.07879348h, -0.024378026h, -0.041883785h, -0.17030984h, 0.23229122h, -0.011237109h, 0.12058088h, 0.20766267h, -0.36519575h, 0.09599417h, -0.1271098h, 0.06990154h, 0.21161246h, 0.041002538h, -0.36046275h, 0.007304667h) * max(-s5, half4(0.0h));
    result += half4x4(0.10873893h, 0.003872542h, -0.13476561h, -0.036068805h, -0.054637462h, 0.02304618h, 0.04707738h, -0.2856381h, 0.07124422h, 0.010866545h, 0.20484549h, -0.008342406h, -0.43660247h, -0.041055538h, 0.33536008h, -0.060022205h) * max(-s6, half4(0.0h));
    result += half4x4(0.1966458h, 0.0016302796h, -0.25712642h, -0.09639119h, -0.006955351h, 0.10882133h, 0.1107341h, 0.062697805h, -0.1074494h, 0.17361663h, 0.6429869h, -0.39846307h, -0.26302996h, 0.048710946h, 0.40387508h, 0.4299715h) * max(-s7, half4(0.0h));
    result += half4x4(0.18948616h, 0.24086732h, -0.064474985h, -0.11069709h, 0.1279659h, -0.13438123h, -0.028438117h, 0.125883h, 0.018153818h, -0.21942288h, 0.020390838h, -0.22797634h, -0.10821287h, -0.17175092h, 0.122016855h, 0.20699544h) * max(-s8, half4(0.0h));
    result += half4(-0.05101961h, -0.060740646h, -0.024465766h, 0.058471628h);
    outTex.write(result, gid);
}

// Anime4K-v3.2-Upscale-CNN-x2-(M)-Conv-4x3x3x8
kernel void anime4k_upscale_m_4(
    texture2d<half, access::sample> conv_3 [[texture(0)]],
    texture2d<half, access::write> outTex [[texture(1)]],
    uint2 gid [[thread_position_in_grid]]
) {
    const float2 pos = pixelCenter(outTex, gid);
    const float2 d = 1.0f / textureSize(conv_3);
    const half4 s0 = conv_3.sample(linearClamp, pos + d * float2(-1.0f, -1.0f));
    const half4 s1 = conv_3.sample(linearClamp, pos + d * float2(-1.0f, 0.0f));
    const half4 s2 = conv_3.sample(linearClamp, pos + d * float2(-1.0f, 1.0f));
    const half4 s3 = conv_3.sample(linearClamp, pos + d * float2(0.0f, -1.0f));
    const half4 s4 = conv_3.sample(linearClamp, pos);
    const half4 s5 = conv_3.sample(linearClamp, pos + d * float2(0.0f, 1.0f));
    const half4 s6 = conv_3.sample(linearClamp, pos + d * float2(1.0f, -1.0f));
    const half4 s7 = conv_3.sample(linearClamp, pos + d * float2(1.0f, 0.0f));
    const half4 s8 = conv_3.sample(linearClamp, pos + d * float2(1.0f, 1.0f));
    half4 result = half4x4(-0.14533128h, 0.07266841h, 0.13238011h, -0.23328504h, 0.031516243h, 0.058471266h, -0.06394412h, 0.090752736h, -0.0042359144h, 0.12357294h, -0.04377495h, 0.0011743477h, 0.05412243h, -0.08146249h, 0.04002749h, -0.032876283h) * max(s0, half4(0.0h));
    result += half4x4(-0.036972385h, -0.15238069h, -0.3453321h, -0.36025128h, 0.07597202h, -0.02368151h, -0.3889606h, 0.34607083h, 0.3133179h, -0.21712309h, -0.4210954h, 0.21450534h, 0.15226828h, 0.25326282h, 0.45327064h, -0.3350824h) * max(s1, half4(0.0h));
    result += half4x4(0.019018406h, -0.33060563h, -0.092601225h, 0.14970545h, 0.1441509h, -0.19228427h, -0.032771986h, 0.26331595h, 0.052981265h, -0.06627376h, -0.08634131h, 0.038706224h, 0.13403937h, -4.4842476e-05h, 0.049002815h, -0.12719193h) * max(s2, half4(0.0h));
    result += half4x4(0.17527401h, -0.0035254909h, -0.047959115h, -0.4526988h, -0.07510284h, 0.0013256798h, -0.07539148h, 0.24220634h, -0.08708839h, -0.14494033h, -0.17085724h, -0.099797316h, 0.0068515535h, -0.08918779h, 0.27164719h, -0.1702649h) * max(s3, half4(0.0h));
    result += half4x4(0.31848368h, 0.48983255h, -0.44140294h, -0.65174145h, -0.004199057h, 0.19494705h, 0.5196497h, -0.027118586h, 0.032509074h, -0.23900363h, -0.14489244h, 0.36314297h, -0.23168536h, -0.20960593h, 0.61471456h, 0.12401275h) * max(s4, half4(0.0h));
    result += half4x4(-0.24317405h, 0.21560913h, 0.15564032h, 0.11606844h, -0.15039803h, -0.59578896h, 0.14100945h, -0.026194477h, 0.37237462h, -0.49472088h, -0.15215331h, -0.38820064h, -0.25089455h, -0.29643852h, -0.09513793h, 0.019779462h) * max(s5, half4(0.0h));
    result += half4x4(0.12498539h, 0.0710632h, -0.25012368h, -0.2272255h, -0.08647026h, 0.12277892h, 0.011025097h, -0.12168395h, -0.13489573h, 0.016708186h, -0.15583871h, -0.057124946h, 0.1216943h, 0.019803725h, 0.06952334h, -0.032985855h) * max(s6, half4(0.0h));
    result += half4x4(0.28794885h, 0.33783793h, -0.14469545h, -0.081780486h, -0.50320613h, -0.067601606h, -0.06847453h, -0.021648854h, -0.34295765h, 0.15071863h, -0.06619896h, -0.084465064h, 0.31909832h, 0.015414661h, 0.14930317h, -0.11295768h) * max(s7, half4(0.0h));
    result += half4x4(0.24530606h, 0.25526014h, 0.09971985h, -0.07749641h, -0.2361951h, -0.07997673h, 0.03617294h, 0.02959561h, -0.4498983h, -0.014073485h, -0.20587012h, 0.06396779h, 0.1262825h, 0.027433183h, 0.14469334h, 0.011538011h) * max(s8, half4(0.0h));
    result += half4x4(-0.038572453h, -0.023108613h, -0.039481267h, -0.012160024h, -0.004521989h, -0.028665857h, 0.04295255h, 0.10580258h, 0.05439479h, -0.072261885h, 0.11030243h, 0.08934696h, 0.09133867h, 0.017547369h, 0.097613186h, 0.05491059h) * max(-s0, half4(0.0h));
    result += half4x4(-0.09972817h, 0.057730395h, 0.12665828h, 0.32861367h, -0.16186063h, 0.0745509h, 0.2394045h, -0.08687853h, -0.034404907h, -0.05843572h, 0.0684561h, -0.1355754h, 0.19248672h, -0.60372186h, 0.12583947h, 0.4388962h) * max(-s1, half4(0.0h));
    result += half4x4(0.10341107h, 0.061113223h, 0.08773817h, -0.082504354h, -0.16612078h, 0.2681751h, 0.019737698h, -0.17122322h, -0.135949h, 0.3048101h, 0.087803006h, 0.11373851h, 0.013192192h, -0.27022064h, 0.35529897h, -0.15321451h) * max(-s2, half4(0.0h));
    result += half4x4(-0.032835662h, 0.11123062h, -0.11322452h, -0.17300649h, 0.04680824h, 0.12849288h, 0.17269878h, -0.048671383h, 0.05189037h, -0.009078046h, 0.22105052h, 0.013008137h, -0.009738674h, 0.15391739h, 0.20969556h, 0.14189166h) * max(-s3, half4(0.0h));
    result += half4x4(-0.47377753h, 0.3038031h, 0.18604809h, 0.1931698h, -0.2964668h, -0.12287907h, -0.7107761h, 0.26619422h, -0.33923018h, 0.19200724h, 0.013786281h, -0.17496964h, 0.079325035h, -0.3694445h, 0.0054486147h, -0.33018264h) * max(-s4, half4(0.0h));
    result += half4x4(0.14903802h, -0.028043179h, 1.5238678e-05h, 0.021232028h, 0.16025065h, 0.14746875h, -0.22831628h, -0.12177345h, 0.038778774h, 0.32188168h, -0.042017702h, 0.27155936h, 0.17920609h, 0.04099755h, 0.28527525h, 0.074623376h) * max(-s5, half4(0.0h));
    result += half4x4(0.057019282h, -0.112741895h, 0.030361209h, 0.14567861h, 0.056265317h, -0.01573537h, -0.06707608h, 0.016657263h, 0.09829025h, -0.026795063h, 0.023042196h, 0.09438241h, -0.025483066h, -0.052787006h, 0.19730279h, 0.021218104h) * max(-s6, half4(0.0h));
    result += half4x4(0.19868211h, -0.01531125h, 0.108596824h, -0.035456363h, 0.0033609823h, 0.057961613h, -0.013726211h, 0.101742364h, 0.33357215h, 0.14468077h, 0.29711527h, -0.24662566h, -0.119014986h, -0.1899639h, 0.11246697h, -0.0035374009h) * max(-s7, half4(0.0h));
    result += half4x4(-0.05602109h, -0.15539522h, 0.010730943h, 0.057116497h, -0.02037749h, 0.084210664h, -0.028235348h, 0.10574697h, 0.056925274h, 0.07922333h, -0.090088h, 0.1615985h, -0.0044301567h, -0.089945644h, 0.024176618h, -0.041844133h) * max(-s8, half4(0.0h));
    result += half4(0.0015292584h, -0.043625206h, -0.09429898h, -0.06280405h);
    outTex.write(result, gid);
}

// Anime4K-v3.2-Upscale-CNN-x2-(M)-Conv-4x3x3x8
kernel void anime4k_upscale_m_5(
    texture2d<half, access::sample> conv_4 [[texture(0)]],
    texture2d<half, access::write> outTex [[texture(1)]],
    uint2 gid [[thread_position_in_grid]]
) {
    const float2 pos = pixelCenter(outTex, gid);
    const float2 d = 1.0f / textureSize(conv_4);
    const half4 s0 = conv_4.sample(linearClamp, pos + d * float2(-1.0f, -1.0f));
    const half4 s1 = conv_4.sample(linearClamp, pos + d * float2(-1.0f, 0.0f));
    const half4 s2 = conv_4.sample(linearClamp, pos + d * float2(-1.0f, 1.0f));
    const half4 s3 = conv_4.sample(linearClamp, pos + d * float2(0.0f, -1.0f));
    const half4 s4 = conv_4.sample(linearClamp, pos);
    const half4 s5 = conv_4.sample(linearClamp, pos + d * float2(0.0f, 1.0f));
    const half4 s6 = conv_4.sample(linearClamp, pos + d * float2(1.0f, -1.0f));
    const half4 s7 = conv_4.sample(linearClamp, pos + d * float2(1.0f, 0.0f));
    const half4 s8 = conv_4.sample(linearClamp, pos + d * float2(1.0f, 1.0f));
    half4 result = half4x4(0.06051604h, -0.028152643h, -0.21418124h, 0.13032125h, 0.42565975h, -0.09571944h, -0.34494513h, 0.30004h, -0.073245734h, -0.028659137h, 0.0032105136h, -0.05009555h, -0.048971225h, 0.04814533h, 0.002843805h, -0.046224426h) * max(s0, half4(0.0h));
    result += half4x4(-0.07495975h, 0.018714864h, 0.21229684h, -0.13614887h, 0.79988647h, -0.0697328h, 0.38232988h, 0.24165109h, 0.25947478h, -0.0009418982h, -0.17369923h, 0.10007766h, 0.024117598h, 0.028611807h, 0.15090801h, -0.06344829h) * max(s1, half4(0.0h));
    result += half4x4(-0.07982219h, 0.0900347h, 0.007609254h, -0.0034791247h, 0.013611781h, -0.13560618h, 0.09685799h, 0.06276075h, 0.134693h, -0.14370437h, -0.25175703h, -0.0016138123h, -0.0075672898h, -0.13325731h, -0.061100446h, 0.0059743375h) * max(s2, half4(0.0h));
    result += half4x4(-0.039018434h, -0.19668463h, -0.43018532h, 0.31886247h, 0.4965479h, 0.114569925h, 0.19110382h, 0.27343535h, 0.0707728h, -0.11877004h, -0.25827697h, 0.37012872h, 0.1474777h, 0.07056952h, -0.14965728h, 0.061595406h) * max(s3, half4(0.0h));
    result += half4x4(0.506543h, -0.16268773h, 0.455319h, -0.0702646h, 0.70102173h, -0.14041683h, 0.70184857h, 0.4817842h, -0.3389246h, -0.14463086h, 0.13763213h, -1.1259074h, 0.47722015h, 0.38352612h, -0.04293366h, -0.5604627h) * max(s4, half4(0.0h));
    result += half4x4(0.17606944h, 0.15897374h, 0.13499324h, 0.29241478h, -0.032824475h, 0.11128662h, -0.22204424h, -0.051803727h, 0.013195331h, -0.42040786h, -0.3950585h, 0.70745844h, 0.38646924h, -0.19080774h, -0.15171832h, -0.10742828h) * max(s5, half4(0.0h));
    result += half4x4(-0.039278325h, 0.18421806h, -0.044948544h, 0.07902063h, -0.2149251h, 0.09913459h, -0.09743655h, -0.26899317h, -0.002695496h, -0.07554527h, -0.22373366h, 0.17830558h, -0.047994815h, -0.06789183h, -0.06755918h, -0.104452066h) * max(s6, half4(0.0h));
    result += half4x4(-0.0493473h, -0.30411786h, -0.056439694h, -0.06582185h, -0.21309847h, 0.100670904h, -0.22966193h, -0.045954112h, 0.12728062h, -0.25081897h, -0.094699375h, -0.4036555h, 0.060854495h, -0.64373237h, -0.21522263h, -0.6683476h) * max(s7, half4(0.0h));
    result += half4x4(0.063481025h, 0.11744312h, -0.043330096h, 0.33817932h, -0.06679828h, -0.23207302h, -0.10188898h, -0.10590511h, 0.058780864h, 0.047292337h, -0.11834696h, 0.10076128h, -0.036641665h, 0.30200714h, -0.0002892557h, -0.10303763h) * max(s8, half4(0.0h));
    result += half4x4(-0.10842604h, 0.042055763h, 0.29702973h, -0.07409644h, -0.030164458h, -0.012098744h, -0.06396587h, -0.08787527h, 0.051854923h, 0.12997511h, 0.11468497h, 0.15022379h, 0.007814715h, 0.014517445h, 0.025484756h, 0.01078619h) * max(-s0, half4(0.0h));
    result += half4x4(-0.29229385h, 0.040265664h, -0.15376821h, 0.075579196h, -0.05593569h, -0.045405343h, 0.12099204h, 0.1571252h, 0.17841713h, 0.04673325h, 0.14550509h, 0.08603346h, -0.049786013h, 0.06121843h, -0.16273825h, -0.13857752h) * max(-s1, half4(0.0h));
    result += half4x4(0.06903744h, 0.2628764h, -0.13582836h, -0.35678583h, -0.13821034h, -0.019381443h, -0.19570538h, -0.09298511h, 0.08965436h, 0.09745909h, 0.20055099h, 0.024967568h, 0.08144204h, 0.004633625h, 0.12809834h, -0.009431525h) * max(-s2, half4(0.0h));
    result += half4x4(0.09784006h, 0.010729353h, 0.046643205h, -0.110926524h, -0.21556224h, 0.00016300633h, 0.122175336h, 0.15004392h, 0.013864355h, 0.24767809h, 0.13865592h, 0.0155424485h, -0.1450483h, -0.15688781h, -0.06195043h, -0.13745981h) * max(-s3, half4(0.0h));
    result += half4x4(0.018991318h, 0.55401963h, 0.11709872h, -0.028442185h, -0.46035343h, -0.10215539h, -0.60193926h, 0.47882316h, -0.23346989h, 0.037200127h, 0.22814943h, -0.08231696h, -0.36430013h, -0.011152757h, 0.48752213h, 0.29796222h) * max(-s4, half4(0.0h));
    result += half4x4(-0.07258066h, -0.023222538h, 0.23230423h, -0.30317304h, 0.03942911h, -0.06899803h, 0.23778579h, 0.07418621h, -0.17443737h, 0.33387753h, 0.007354842h, -0.123447575h, -0.1745315h, 0.11071779h, -0.11949625h, -0.22832453h) * max(-s5, half4(0.0h));
    result += half4x4(-0.024909232h, -0.0308135h, 0.12170621h, -0.13298757h, 0.045828197h, -0.1532345h, -0.06633672h, 0.23591088h, 0.04964077h, 0.14091493h, 0.038343724h, -0.029780807h, 0.05762822h, -0.048930667h, -0.02434709h, 0.07109019h) * max(-s6, half4(0.0h));
    result += half4x4(-0.16039175h, 0.3004474h, -0.17278233h, 0.13677922h, 0.18838613h, 0.15054552h, 0.32901475h, -0.1288333h, 0.26378244h, -0.05119892h, 0.34533516h, 0.25180495h, 0.19452183h, 0.0843233h, -0.08029368h, 0.39877903h) * max(-s7, half4(0.0h));
    result += half4x4(-0.07097129h, -0.26492423h, -0.055032317h, -0.093516104h, -0.11795062h, 0.04086253h, -0.07989471h, 0.059686553h, 0.09378249h, 0.45851848h, 0.2510942h, 0.19599153h, 0.019765077h, -0.02920918h, -0.04125142h, -0.13859107h) * max(-s8, half4(0.0h));
    result += half4(0.04400571h, -0.04015565h, 0.0140529545h, 0.05474095h);
    outTex.write(result, gid);
}

// Anime4K-v3.2-Upscale-CNN-x2-(M)-Conv-4x3x3x8
kernel void anime4k_upscale_m_6(
    texture2d<half, access::sample> conv_5 [[texture(0)]],
    texture2d<half, access::write> outTex [[texture(1)]],
    uint2 gid [[thread_position_in_grid]]
) {
    const float2 pos = pixelCenter(outTex, gid);
    const float2 d = 1.0f / textureSize(conv_5);
    const half4 s0 = conv_5.sample(linearClamp, pos + d * float2(-1.0f, -1.0f));
    const half4 s1 = conv_5.sample(linearClamp, pos + d * float2(-1.0f, 0.0f));
    const half4 s2 = conv_5.sample(linearClamp, pos + d * float2(-1.0f, 1.0f));
    const half4 s3 = conv_5.sample(linearClamp, pos + d * float2(0.0f, -1.0f));
    const half4 s4 = conv_5.sample(linearClamp, pos);
    const half4 s5 = conv_5.sample(linearClamp, pos + d * float2(0.0f, 1.0f));
    const half4 s6 = conv_5.sample(linearClamp, pos + d * float2(1.0f, -1.0f));
    const half4 s7 = conv_5.sample(linearClamp, pos + d * float2(1.0f, 0.0f));
    const half4 s8 = conv_5.sample(linearClamp, pos + d * float2(1.0f, 1.0f));
    half4 result = half4x4(-0.014236042h, -0.0031431736h, -0.1551387h, 0.12515116h, -0.28528872h, 0.36161992h, 0.15750743h, -0.17111474h, 0.13792591h, -0.0657419h, -0.17471549h, 0.14650472h, 0.034169197h, -0.019157575h, 0.23520657h, -0.20358163h) * max(s0, half4(0.0h));
    result += half4x4(0.02015035h, 0.12993371h, 0.11199667h, -0.09854378h, 0.5001741h, 0.03462961h, 0.24919736h, 0.08505297h, -0.20902094h, -0.24141377h, -0.15360375h, 0.049974803h, -0.037157424h, -0.048510186h, 0.20106035h, -0.118480384h) * max(s1, half4(0.0h));
    result += half4x4(0.086798504h, -0.009607818h, 0.034812123h, -0.005187592h, 0.0351509h, 0.021755h, -0.04996161h, -0.041231696h, 0.0020545553h, 0.015730752h, -0.07507172h, 0.018597523h, -0.02393343h, 0.07624775h, 0.03892451h, -0.0025574185h) * max(s2, half4(0.0h));
    result += half4x4(0.035725456h, 0.06809103h, 0.51926994h, -0.39983147h, -0.16402833h, -0.1243394h, -0.25922915h, 0.28285915h, 0.15959994h, -0.2351732h, 0.2650535h, -0.30193794h, -0.11468332h, 0.050777763h, -0.51894253h, 0.4408367h) * max(s3, half4(0.0h));
    result += half4x4(-0.27042082h, 0.22243942h, 0.14902467h, 0.38428563h, 0.46612173h, 0.5169912h, -0.22330502h, -0.11300288h, -0.36141354h, 0.0668681h, 0.2984152h, 0.1275798h, -0.24121419h, 0.2952039h, -0.45109174h, -0.3822957h) * max(s4, half4(0.0h));
    result += half4x4(0.26543504h, -0.05742226h, -0.052103903h, -0.013124308h, -0.14358385h, -0.04024543h, 0.07665455h, -0.012301872h, -0.18752757h, -0.03913891h, 0.038205814h, -0.006583095h, -0.25550908h, -0.25725332h, -0.12454206h, -0.0058936924h) * max(s5, half4(0.0h));
    result += half4x4(-0.0018946569h, 0.019746022h, -0.13080788h, 0.11450627h, -0.013743845h, -0.027179785h, -0.14425103h, 0.07109661h, 0.023703793h, 0.086905524h, 0.03151253h, 0.0132474145h, 0.041018624h, 0.04548913h, 0.2718715h, -0.20008296h) * max(s6, half4(0.0h));
    result += half4x4(-0.076830454h, 0.11652955h, 0.5068201h, -0.3082819h, 0.058615055h, -0.006765798h, -0.057522714h, 0.049981344h, -0.006897243h, -0.21763432h, 0.16896053h, -0.21176189h, -0.061227098h, 0.03566485h, 0.08901554h, -0.050980624h) * max(s7, half4(0.0h));
    result += half4x4(0.02327798h, 0.07662976h, 0.034811985h, -0.03238033h, -0.0021881019h, -0.030997375h, -0.069672935h, 0.04040273h, -0.1217442h, 0.104173124h, 0.09862539h, 0.020557549h, -0.022286594h, 0.10287763h, -0.021694934h, 0.07542515h) * max(s8, half4(0.0h));
    result += half4x4(0.124069154h, -0.08579466h, -0.07816314h, 0.11332851h, -0.034682628h, -0.11038275h, 0.04750615h, -0.096100725h, 0.039588403h, -0.15149672h, -0.05529172h, 0.034304325h, -0.022520235h, -0.05023852h, -0.2674731h, 0.21886522h) * max(-s0, half4(0.0h));
    result += half4x4(-0.1948599h, -0.14946899h, -0.39548838h, 0.18042913h, -0.007919619h, 0.19826505h, 0.23789087h, 0.009140256h, 0.11857748h, 0.18215668h, 0.13606293h, -0.09209675h, -0.080678545h, -0.020431137h, -0.07728839h, -0.051353537h) * max(-s1, half4(0.0h));
    result += half4x4(-0.07616472h, -0.0032800382h, -0.045657665h, -0.039144326h, -0.37786487h, -0.08877774h, 0.053579114h, -0.070886396h, 0.011311804h, 0.107276045h, 0.013236154h, 0.009832061h, 0.08292063h, 0.12258811h, 0.0005569043h, -0.009806432h) * max(-s2, half4(0.0h));
    result += half4x4(-0.28062925h, 0.15946878h, -0.1021801h, -0.06471589h, -0.26999477h, 0.21230288h, -0.14243907h, 0.2555922h, -0.09608517h, 0.26339412h, 0.20891234h, -0.23538485h, 0.33958244h, -0.12569186h, 0.43289876h, -0.33462036h) * max(-s3, half4(0.0h));
    result += half4x4(0.16265294h, 0.2625464h, -0.34452894h, 0.2233622h, 0.13850005h, -0.42999864h, -0.5385177h, -0.11035979h, 0.51662h, -0.78238726h, -0.09422375h, 0.83759475h, 0.44468537h, 0.14301361h, 0.108906105h, 1.1596143h) * max(-s4, half4(0.0h));
    result += half4x4(-0.73757625h, -0.12369605h, 0.23523071h, 0.006587637h, -0.15445381h, 0.22757277h, 0.052819528h, 0.10183905h, -0.07912228h, -0.16998893h, -0.13360223h, 0.014348178h, -0.17778571h, -0.41047302h, 0.10241381h, -0.08526306h) * max(-s5, half4(0.0h));
    result += half4x4(0.14712952h, 0.048995696h, 0.05299946h, -0.06817572h, 0.1498064h, -0.079825334h, 0.40354064h, -0.31789717h, -0.1998377h, 0.00955295h, -0.32318407h, 0.30898204h, -0.039571725h, -0.026203401h, -0.16292085h, 0.08574385h) * max(-s6, half4(0.0h));
    result += half4x4(-0.6353329h, -0.56000775h, -0.17279743h, 0.18198174h, -0.19555812h, 0.056538377h, 0.34365895h, -0.07799055h, 0.19011354h, -0.13952748h, 0.029196098h, -0.19596763h, -0.069196045h, -0.17402656h, 0.07948411h, -0.016226962h) * max(-s7, half4(0.0h));
    result += half4x4(0.25592864h, 0.083498634h, -0.28515807h, 0.10789751h, 0.0043962947h, 0.07085363h, 0.048724182h, -0.025131436h, -0.0049440865h, -0.033094388h, -0.032935806h, 0.04266025h, 0.20026933h, 0.0927841h, -0.006839351h, -0.013012285h) * max(-s8, half4(0.0h));
    result += half4(0.02021373h, 0.0014037411h, 0.0012718709h, 0.017278494h);
    outTex.write(result, gid);
}

// Anime4K-v3.2-Upscale-CNN-x2-(M)-Conv-4x1x1x56
kernel void anime4k_upscale_m_7(
    texture2d<half, access::sample> conv [[texture(0)]],
    texture2d<half, access::sample> conv_1 [[texture(1)]],
    texture2d<half, access::sample> conv_2 [[texture(2)]],
    texture2d<half, access::sample> conv_3 [[texture(3)]],
    texture2d<half, access::sample> conv_4 [[texture(4)]],
    texture2d<half, access::sample> conv_5 [[texture(5)]],
    texture2d<half, access::sample> conv_6 [[texture(6)]],
    texture2d<half, access::write> outTex [[texture(7)]],
    uint2 gid [[thread_position_in_grid]]
) {
    const float2 pos = pixelCenter(outTex, gid);
    const half4 s0 = conv.sample(linearClamp, pos);
    const half4 s1 = conv_1.sample(linearClamp, pos);
    const half4 s2 = conv_2.sample(linearClamp, pos);
    const half4 s3 = conv_3.sample(linearClamp, pos);
    const half4 s4 = conv_4.sample(linearClamp, pos);
    const half4 s5 = conv_5.sample(linearClamp, pos);
    const half4 s6 = conv_6.sample(linearClamp, pos);
    half4 result = half4x4(-0.0067711817h, 0.08160003h, 0.0247279h, 0.03084815h, -0.026977416h, -0.02120602h, -0.025078611h, -0.029852165h, -0.011627478h, -0.012742972h, 0.022736797h, -0.0028815821h, -0.007515677h, 0.0172887h, -0.023259213h, 0.009608947h) * max(s0, half4(0.0h));
    result += half4x4(-0.028660107h, -0.014015208h, -0.027838672h, -0.013171922h, 0.0029435428h, 0.027047642h, -0.017478354h, 0.022834882h, -0.037572853h, -0.0034044068h, -0.0149029335h, -0.013362301h, 0.009827443h, -0.015742151h, -0.0074795415h, -0.0022266617h) * max(-s0, half4(0.0h));
    result += half4x4(-0.07579662h, -0.039754186h, -0.066026606h, -0.046816852h, 0.1099032h, 0.043956704h, 0.073109835h, 0.04680284h, -0.06896613h, -0.008838632h, -0.044584926h, -0.01319039h, -0.0021152915h, -0.04503326h, 0.027061926h, -0.028334105h) * max(s1, half4(0.0h));
    result += half4x4(0.15458213h, 0.059769996h, 0.09327123h, -0.028782733h, 0.023459995h, -0.15390377h, -0.13432898h, -0.1127775h, 0.072764635h, -0.0020463336h, 0.034736466h, -0.0012086042h, -0.05847183h, -0.029952323h, 0.052969377h, 0.09590908h) * max(-s1, half4(0.0h));
    result += half4x4(-0.07476772h, -0.016574614h, 0.04131183h, 0.017335678h, 0.009654406h, 0.072183535h, -0.002266456h, 0.086873695h, 9.310129e-05h, 0.0056416965h, -0.004188391h, 0.023132093h, -0.05183336h, -0.025825873h, -0.03684392h, -0.0075729224h) * max(s2, half4(0.0h));
    result += half4x4(0.00878842h, 0.03869637h, -0.035759524h, 0.003345386h, -0.064184256h, -0.034568302h, -0.06672922h, -0.0686381h, -0.06794392h, -0.10685906h, 0.04679947h, -0.012535639h, 0.006932529h, -0.007783515h, 0.109123886h, 0.13804391h) * max(-s2, half4(0.0h));
    result += half4x4(-0.03160699h, 0.050473h, -0.09030729h, 0.0649397h, 0.11466501h, 0.17912874h, -0.0081851315h, 0.052244574h, 0.051632743h, 0.061941486h, 0.06546816h, 0.12174249h, -0.05104755h, -0.018193979h, -0.032196652h, -0.035292786h) * max(s3, half4(0.0h));
    result += half4x4(0.013612735h, -0.0024100312h, -0.068611205h, -0.07369285h, -0.019647537h, -0.066944756h, -0.010012875h, -0.06785739h, -0.062246565h, -0.087313406h, -0.044278186h, -0.09368995h, 0.052555013h, 0.13604961h, 0.05645059h, 0.08763303h) * max(-s3, half4(0.0h));
    result += half4x4(0.04218486h, -0.05028401h, 0.059086576h, -0.03545452h, 0.027737848h, 0.0043074046h, 0.0011001764h, -0.073026665h, -0.04094988h, 0.044061556h, -0.009812515h, 0.06841999h, -0.06612581h, 0.037223976h, -0.07759491h, -0.04356598h) * max(s4, half4(0.0h));
    result += half4x4(-0.027558247h, 0.014248466h, -0.019813016h, -0.058107473h, -0.016717663h, -0.020424338h, 0.0053625097h, -0.009917319h, 0.013678771h, 0.0113340765h, 0.0061787106h, -0.036083996h, -0.020179711h, -0.011310535h, 0.054827053h, -0.0008278952h) * max(-s4, half4(0.0h));
    result += half4x4(0.028690035h, -0.012079616h, 0.11931408h, -0.048533775h, 0.069336995h, 0.0049852817h, 0.013774468h, 0.035233382h, -0.07384821h, 0.0003354423h, -0.0059171803h, -0.04503906h, 0.08727279h, 0.005138857h, -0.17724465h, 0.055782065h) * max(s5, half4(0.0h));
    result += half4x4(-0.20744391h, 0.24348328h, -0.3145766h, 0.17026486h, -0.022870807h, -0.01648648h, -0.05912279h, -0.012555373h, -0.066004686h, 0.03182394h, 0.16285324h, -0.1221846h, -0.31816196h, 0.007928748h, 0.43180224h, -0.015949022h) * max(-s5, half4(0.0h));
    result += half4x4(0.16363169h, 0.14781676h, -0.2377973h, -0.1571377h, -0.09038187h, 0.0046504294h, 0.033955004h, -0.051421452h, 0.046735536h, 0.006827522h, -0.121338h, 0.12671822h, 0.15833299h, -0.1858712h, -0.1942371h, 0.17336044h) * max(s6, half4(0.0h));
    result += half4x4(-0.018145572h, -0.015550516h, 0.044410378h, 0.046016492h, 0.084021375h, 0.05327457h, -0.008270992h, -0.045435544h, 0.07185879h, -0.131923h, 0.26721445h, -0.26745328h, -0.07093472h, 0.042701527h, 0.13793674h, -0.095621444h) * max(-s6, half4(0.0h));
    result += half4(0.016836504h, 0.010161949h, 0.021351453h, 0.01278978h);
    outTex.write(result, gid);
}

// Anime4K-v3.2-Upscale-CNN-x2-(M)-Depth-to-Space
kernel void anime4k_upscale_m_8(
    texture2d<half, access::sample> mainTex [[texture(0)]],
    texture2d<half, access::sample> conv_last [[texture(1)]],
    texture2d<half, access::write> outTex [[texture(2)]],
    uint2 gid [[thread_position_in_grid]]
) {
    const float2 pos = pixelCenter(outTex, gid);
    const float2 size = textureSize(conv_last);
    const float2 f = fract(pos * size);
    const int2 i = int2(f * 2.0f);
    const float2 at = (float2(0.5f) - f) / size + pos;
    const half c0 = conv_last.sample(linearClamp, at)[i.y * 2 + i.x];
    const half c1 = c0;
    const half c2 = c1;
    const half c3 = c2;
    outTex.write(half4(c0, c1, c2, c3) + mainTex.sample(linearClamp, pos), gid);
}

// Anime4K-v3.2-Upscale-CNN-x2-(S)-Conv-4x3x3x3
kernel void anime4k_upscale_s_0(
    texture2d<half, access::sample> mainTex [[texture(0)]],
    texture2d<half, access::write> outTex [[texture(1)]],
    uint2 gid [[thread_position_in_grid]]
) {
    const float2 pos = pixelCenter(outTex, gid);
    const float2 d = 1.0f / textureSize(mainTex);
    const half4 s0 = mainTex.sample(linearClamp, pos + d * float2(-1.0f, -1.0f));
    const half4 s1 = mainTex.sample(linearClamp, pos + d * float2(-1.0f, 0.0f));
    const half4 s2 = mainTex.sample(linearClamp, pos + d * float2(-1.0f, 1.0f));
    const half4 s3 = mainTex.sample(linearClamp, pos + d * float2(0.0f, -1.0f));
    const half4 s4 = mainTex.sample(linearClamp, pos);
    const half4 s5 = mainTex.sample(linearClamp, pos + d * float2(0.0f, 1.0f));
    const half4 s6 = mainTex.sample(linearClamp, pos + d * float2(1.0f, -1.0f));
    const half4 s7 = mainTex.sample(linearClamp, pos + d * float2(1.0f, 0.0f));
    const half4 s8 = mainTex.sample(linearClamp, pos + d * float2(1.0f, 1.0f));
    half4 result = half4x4(-0.0057322932h, 0.12928207h, -0.056848746h, 0.18680117h, -0.0306273h, 0.25602463h, 0.053723164h, 0.20419341h, 0.0018709862h, 0.022848232h, -0.04105527h, 0.10169034h, 0.0h, 0.0h, 0.0h, 0.0h) * s0;
    result += half4x4(0.009471417h, -0.12957802h, 0.096014425h, 0.21836184h, 0.00021601951h, -0.22997683h, 0.23666254h, 0.41192335h, 0.021762101h, 0.0047863554h, 0.008233427h, 0.108514786h, 0.0h, 0.0h, 0.0h, 0.0h) * s1;
    result += half4x4(-0.01156376h, -0.18988979h, 0.04614705h, -0.044767227h, 0.01050636h, -0.26426336h, 0.23741047h, 0.0027636609h, -0.027718676h, -0.14202335h, -0.016650287h, -0.06637125h, 0.0h, 0.0h, 0.0h, 0.0h) * s2;
    result += half4x4(0.057809234h, -0.11033858h, 0.056533534h, -0.06292466h, 0.13880666h, -0.18710336h, 0.2441031h, -0.25326246h, 0.0032683122h, -0.026437074h, 0.0023248852h, 7.640766e-05h, 0.0h, 0.0h, 0.0h, 0.0h) * s3;
    result += half4x4(-0.49110603h, 0.4429004h, -0.44015464h, -0.41174838h, -0.87738293h, 0.7808468h, -1.0929365h, -0.59699076h, -0.18409836h, 0.185138h, -0.11773224h, -0.17097276h, 0.0h, 0.0h, 0.0h, 0.0h) * s4;
    result += half4x4(0.10580959h, -0.055947904h, -0.03431237h, -0.080236495h, 0.14862584h, -0.15393938h, -0.18872876h, -0.3170681h, 0.03559387h, -0.003990826h, 0.021298569h, 0.012844483h, 0.0h, 0.0h, 0.0h, 0.0h) * s5;
    result += half4x4(-0.040715586h, -0.25781113h, 0.08896714h, -0.1225879h, -0.15790503h, -0.54010904h, 0.29588607h, 0.10401059h, 0.003413123h, -0.108357325h, 0.0112870345h, -0.11888622h, 0.0h, 0.0h, 0.0h, 0.0h) * s6;
    result += half4x4(0.0049315444h, 0.02376202h, -0.08224771h, 0.121118225h, -0.041512914h, -0.027994309h, -0.585988h, -0.069672115h, -0.017247835h, 0.0056576864h, 0.04319012h, 0.055003505h, 0.0h, 0.0h, 0.0h, 0.0h) * s7;
    result += half4x4(0.37521392h, 0.15916082h, 0.059708964h, 0.19046007h, 0.8120325h, 0.38343868h, 0.3436578h, 0.5287958h, 0.16570656h, 0.06957687h, 0.014022592h, 0.074799836h, 0.0h, 0.0h, 0.0h, 0.0h) * s8;
    result += half4(-0.01050964h, -0.00939481h, 0.17684458h, 0.027366742h);
    outTex.write(result, gid);
}

// Anime4K-v3.2-Upscale-CNN-x2-(S)-Conv-4x3x3x8
kernel void anime4k_upscale_s_1(
    texture2d<half, access::sample> conv [[texture(0)]],
    texture2d<half, access::write> outTex [[texture(1)]],
    uint2 gid [[thread_position_in_grid]]
) {
    const float2 pos = pixelCenter(outTex, gid);
    const float2 d = 1.0f / textureSize(conv);
    const half4 s0 = conv.sample(linearClamp, pos + d * float2(-1.0f, -1.0f));
    const half4 s1 = conv.sample(linearClamp, pos + d * float2(-1.0f, 0.0f));
    const half4 s2 = conv.sample(linearClamp, pos + d * float2(-1.0f, 1.0f));
    const half4 s3 = conv.sample(linearClamp, pos + d * float2(0.0f, -1.0f));
    const half4 s4 = conv.sample(linearClamp, pos);
    const half4 s5 = conv.sample(linearClamp, pos + d * float2(0.0f, 1.0f));
    const half4 s6 = conv.sample(linearClamp, pos + d * float2(1.0f, -1.0f));
    const half4 s7 = conv.sample(linearClamp, pos + d * float2(1.0f, 0.0f));
    const half4 s8 = conv.sample(linearClamp, pos + d * float2(1.0f, 1.0f));
    half4 result = half4x4(-0.011029496h, 0.05866063h, -0.09460646h, -0.017664742h, -0.022488879h, 0.18384217h, -0.00397663h, -0.064733066h, 0.08466802h, 0.10667488h, 8.0212536e-05h, 0.0908869h, 0.13580276h, 0.00097438256h, 0.12176522h, -0.08218466h) * max(s0, half4(0.0h));
    result += half4x4(0.16062798h, -0.10190268h, 0.03280682h, 0.05621916h, -0.009684231h, -0.08464307h, 0.17058301h, -0.096469186h, 0.1967505h, -0.1450099h, 0.093607284h, -0.28240147h, -0.21377413h, 0.10079291h, -0.1741522h, 0.17330575h) * max(s1, half4(0.0h));
    result += half4x4(-0.060160473h, 0.06316997h, 0.0046929033h, -0.049405966h, 0.13851729h, 0.06830702h, -0.0586872h, -0.040827133h, 0.007052838h, -0.03576886h, -0.111261636h, 0.039155316h, -0.07380389h, -0.09369825h, 0.04471156h, 0.09678487h) * max(s2, half4(0.0h));
    result += half4x4(-0.36683616h, -0.035950605h, -0.24414362h, -0.009159744h, 0.19335322h, -0.099253505h, 0.075083904h, -0.00076695543h, 0.65291303h, -0.25599423h, 0.19827642h, 0.065899536h, -0.07423247h, -0.068967685h, 0.0050554527h, -0.060272824h) * max(s3, half4(0.0h));
    result += half4x4(-0.020688485h, -0.83178276h, 0.11104878h, 0.26454413h, 0.13655476h, 0.37675047h, -0.22219229h, -0.01751935h, 0.44552696h, 0.92510307h, 0.16063261h, -0.62011045h, 0.19366647h, -0.06996067h, -0.2504841h, 0.00803723h) * max(s4, half4(0.0h));
    result += half4x4(0.0051537007h, -0.057168536h, -0.16110587h, 0.25232598h, -0.04447099h, 0.11997351h, 0.14808103h, -0.34443566h, -0.26212573h, -0.21970181h, 0.2724405h, 0.21050811h, -0.07949061h, -0.064808235h, -0.21208277h, -0.0042361654h) * max(s5, half4(0.0h));
    result += half4x4(-0.0888952h, -0.20169449h, 0.19144905h, -0.016882861h, -0.013283103h, 0.07552998h, -0.24686803h, 0.012453213h, -0.065454446h, -0.016123284h, -0.47316182h, 0.070926026h, 0.09219782h, 0.13118166h, 0.074736096h, 0.0077910526h) * max(s6, half4(0.0h));
    result += half4x4(0.5832154h, 0.1138069h, -0.039765622h, 0.3182784h, -0.25497997h, 0.0013993139h, 0.39285088h, -0.48511526h, -0.39891505h, -0.19094779h, -0.082146175h, -0.20826934h, 0.020590555h, -0.0012490178h, -0.4398621h, 0.14377014h) * max(s7, half4(0.0h));
    result += half4x4(0.21917395h, 3.4314657e-05h, 0.25734863h, -0.3433305h, 0.015720673h, 0.2676127h, -0.06807297h, 0.15040149h, -0.23638041h, -0.0050233034h, -0.13666134h, 0.4542111h, -0.033572577h, -0.08450588h, -0.23341487h, 0.053490847h) * max(s8, half4(0.0h));
    result += half4x4(-0.17482175h, 0.057647135h, 0.33135444h, 0.0850751h, -0.1718849h, -0.0854123h, 0.036795795h, -0.13874969h, -0.10903869h, -0.19007301h, -0.06064334h, -0.03786032h, -0.036696054h, 0.07844446h, 0.012523185h, -0.01562906h) * max(-s0, half4(0.0h));
    result += half4x4(-0.04411997h, -0.10331819h, 0.10050193h, 0.12406485h, 0.07431592h, 0.30109692h, -0.17511666h, -0.13263564h, -0.10192587h, 0.07821255h, -0.22415096h, 0.25552443h, 0.17881326h, -0.13914281h, 0.109979235h, -0.0016463579h) * max(-s1, half4(0.0h));
    result += half4x4(-0.01911644h, -0.15412527h, 0.028903123h, 0.20831817h, 0.00375175h, 0.08110953h, 0.074919395h, -0.17581624h, -0.015677985h, 0.06504228h, 0.08817818h, -0.12518327h, -0.09537373h, 0.028905088h, -0.051288474h, 0.054334078h) * max(-s2, half4(0.0h));
    result += half4x4(0.2852779h, -0.28924024h, 0.36805123h, 0.21079305h, -0.28336474h, 0.1679663h, -0.08641141h, -0.10699407h, -0.16090055h, 0.1287612h, -0.15910125h, 0.05734755h, 0.15883245h, 0.0053026294h, 0.080674745h, 0.0505137h) * max(-s3, half4(0.0h));
    result += half4x4(0.17639062h, 0.3790122h, -0.19588692h, -0.020314282h, 0.26197383h, 0.09014768h, 0.19696823h, -0.41025418h, -0.08308115h, -0.33279485h, -0.22528782h, 0.06172439h, -0.1365661h, -0.13094363h, -0.005086559h, 0.089024484h) * max(-s4, half4(0.0h));
    result += half4x4(0.05262993h, 0.0006296959h, 0.1657725h, -0.32591924h, 0.12126701h, 0.061543245h, -0.10526848h, 0.041583937h, 0.094976954h, 0.09416157h, -0.22019257h, -0.058390073h, -0.2073888h, 0.057273377h, 0.19558284h, 0.004208022h) * max(-s5, half4(0.0h));
    result += half4x4(0.30005738h, 0.18478931h, -0.23342943h, 0.22455733h, -0.016488122h, 0.099634305h, 0.31620836h, -0.15731157h, 0.09595808h, 0.0013774688h, 0.48273298h, -0.07027936h, -0.18764344h, -0.26194447h, -0.11794225h, -0.012173601h) * max(-s6, half4(0.0h));
    result += half4x4(0.117986746h, -0.13846518h, -0.019614812h, -0.3011192h, 0.5501164h, 0.3408611h, -0.40090847h, 0.15706886h, 0.13050972h, 0.051776595h, 0.20792943h, 0.23389706h, -0.22965533h, -0.053367328h, 0.3911586h, -0.032988597h) * max(-s7, half4(0.0h));
    result += half4x4(0.054753624h, -0.008485731h, -0.2451672h, 0.17528129h, 0.13657846h, 0.010480436h, 0.07651423h, -0.43316832h, 0.12736236h, 0.13804524h, 0.12529011h, -0.30946237h, -0.14423579h, 0.08403089h, 0.24335162h, 0.057288036h) * max(-s8, half4(0.0h));
    result += half4(0.012077211h, 0.013045883h, 0.0380778h, -0.02908858h);
    outTex.write(result, gid);
}

// Anime4K-v3.2-Upscale-CNN-x2-(S)-Conv-4x3x3x8
kernel void anime4k_upscale_s_2(
    texture2d<half, access::sample> conv_1 [[texture(0)]],
    texture2d<half, access::write> outTex [[texture(1)]],
    uint2 gid [[thread_position_in_grid]]
) {
    const float2 pos = pixelCenter(outTex, gid);
    const float2 d = 1.0f / textureSize(conv_1);
    const half4 s0 = conv_1.sample(linearClamp, pos + d * float2(-1.0f, -1.0f));
    const half4 s1 = conv_1.sample(linearClamp, pos + d * float2(-1.0f, 0.0f));
    const half4 s2 = conv_1.sample(linearClamp, pos + d * float2(-1.0f, 1.0f));
    const half4 s3 = conv_1.sample(linearClamp, pos + d * float2(0.0f, -1.0f));
    const half4 s4 = conv_1.sample(linearClamp, pos);
    const half4 s5 = conv_1.sample(linearClamp, pos + d * float2(0.0f, 1.0f));
    const half4 s6 = conv_1.sample(linearClamp, pos + d * float2(1.0f, -1.0f));
    const half4 s7 = conv_1.sample(linearClamp, pos + d * float2(1.0f, 0.0f));
    const half4 s8 = conv_1.sample(linearClamp, pos + d * float2(1.0f, 1.0f));
    half4 result = half4x4(-0.036115196h, -0.06971895h, -0.07508942h, 0.016036168h, 0.12120111h, 0.24536026h, 0.044755507h, -0.20663576h, 0.029635755h, -0.15427187h, 0.027148994h, -0.20795093h, 0.10170582h, 0.077919215h, 0.66063017h, -0.4632968h) * max(s0, half4(0.0h));
    result += half4x4(-0.0052889925h, -0.019060908h, -0.08660142h, -0.022095207h, -0.08097976h, -0.015142803h, -0.18552722h, -0.078493506h, -0.16293915h, -0.20099808h, -0.08370822h, 0.3701389h, 0.09094984h, 0.2487225h, 0.24338846h, 0.044003833h) * max(s1, half4(0.0h));
    result += half4x4(-0.061406493h, -0.017232792h, -0.10917424h, 0.11203319h, 0.040699825h, -0.019294346h, 0.084953666h, -0.018133596h, 0.07209552h, 0.016069936h, 0.17805555h, -0.089537814h, 0.15809004h, 0.1027023h, 0.15044671h, -0.15530108h) * max(s2, half4(0.0h));
    result += half4x4(0.0948676h, -0.040305693h, -0.005591629h, -0.048048403h, -0.07547777h, 0.056606572h, 0.021390207h, 0.32600567h, -0.20805131h, -0.099587254h, 0.029613169h, 0.0092129605h, -0.29429698h, -0.09898621h, 0.44470885h, -0.89487344h) * max(s3, half4(0.0h));
    result += half4x4(-0.122259885h, 0.11445877h, 0.06666907h, 0.1869428h, -0.1553992h, -0.1658741h, 0.2988138h, -0.57746625h, -0.34609964h, 0.11169158h, -0.41877756h, 0.38075635h, 0.21293911h, 0.09640372h, -0.12754214h, -0.08026104h) * max(s4, half4(0.0h));
    result += half4x4(0.15128808h, 0.050087795h, 0.09219755h, -0.18080945h, 0.0044571217h, -0.046019405h, -0.1289922h, 0.20305426h, 0.19601224h, 0.04667917h, 0.17465587h, 0.027672665h, 0.18441725h, 0.06845396h, 0.11288585h, -0.23283863h) * max(s5, half4(0.0h));
    result += half4x4(-0.072962h, -0.06639447h, 0.049347494h, -0.1386401h, 0.10396071h, 0.08187777h, -0.04280746h, 0.07390891h, 0.06628344h, 0.037797406h, 0.021885803h, -0.013147403h, 0.22376558h, 0.36243078h, 0.12874891h, -0.0023783944h) * max(s6, half4(0.0h));
    result += half4x4(0.074945286h, 0.16045591h, -0.11798349h, 0.12910712h, 0.054760084h, -0.095626175h, -0.047832094h, 0.03493912h, 0.11817307h, 0.037452437h, -0.14301221h, -0.027356789h, -0.052390423h, 0.11373512h, 0.07686775h, 0.010008694h) * max(s7, half4(0.0h));
    result += half4x4(-0.023999173h, -0.091900624h, 0.02388157h, 0.03173873h, 0.0065633506h, -0.033716757h, -0.1198324h, 0.12057766h, 0.026465805h, -0.07517131h, -0.07760598h, 0.060463097h, 0.07345541h, 0.046037503h, 0.21101558h, -0.26785463h) * max(s8, half4(0.0h));
    result += half4x4(0.15544604h, -0.03902825h, 0.04630384h, -0.25173616h, -0.0691359h, 0.07476507h, 0.009071253h, 0.089964196h, -0.26539803h, -0.3958477h, -0.22155671h, 0.20735882h, -0.105860494h, -0.003996804h, -0.044815883h, 0.39544627h) * max(-s0, half4(0.0h));
    result += half4x4(0.6169709h, 0.23717614h, -0.37884676h, -0.7484867h, 0.020169826h, -0.30718836h, 1.0965588h, -0.20711036h, -0.39149985h, -0.06843563h, -0.06522909h, 0.103805855h, 0.03265825h, -0.15137726h, 0.12837899h, -0.01294922h) * max(-s1, half4(0.0h));
    result += half4x4(-0.23638196h, -0.4560866h, -0.11948684h, -0.1464144h, 0.10690008h, 0.007835961h, 0.11864342h, -0.13101323h, -0.16509797h, 0.075027354h, 0.08122998h, 0.13451207h, 0.0011890623h, 0.052157886h, 0.08372405h, -0.07085038h) * max(-s2, half4(0.0h));
    result += half4x4(-0.21997726h, -0.16488647h, -0.0291317h, 0.17997476h, 0.1493211h, 0.027494298h, 0.0034613227h, -0.3207727h, 0.18699001h, 0.14728633h, -0.042895135h, -0.07612043h, 0.125076h, -0.14714554h, -0.03480009h, -0.22753975h) * max(-s3, half4(0.0h));
    result += half4x4(-0.5342686h, -0.7426105h, -0.38294584h, 0.42549992h, 0.46053204h, 0.7867879h, 0.106234804h, -0.041163098h, 0.5198579h, -0.5219404h, 0.14809476h, -0.41802374h, 0.06810794h, -0.15122683h, -0.047409h, 0.13178343h) * max(-s4, half4(0.0h));
    result += half4x4(-0.50428164h, 0.18220626h, 0.35510704h, -0.081787474h, 0.03155813h, 0.019284263h, 0.0032388573h, -0.20513348h, -0.05385551h, 0.17803182h, -0.26206362h, 0.2870375h, 0.008557827h, 0.08401449h, -0.027598893h, -0.010791235h) * max(-s5, half4(0.0h));
    result += half4x4(0.16657415h, 0.067647465h, 0.093076974h, -0.14438486h, -0.10017002h, 0.0022367141h, 0.03250936h, -0.052794546h, -0.009178676h, -0.019673595h, -0.0016697067h, -0.15424626h, -0.112123474h, -0.11079971h, 0.011987111h, -0.11747758h) * max(-s6, half4(0.0h));
    result += half4x4(-0.023021797h, -0.058703423h, -0.037978355h, -0.062433913h, -0.13130441h, 0.048656322h, 0.056839373h, 0.109036915h, -0.07823158h, 0.14785293h, 0.058555078h, -0.11679035h, -0.14002073h, 0.07395252h, 0.098268874h, -0.06710464h) * max(-s7, half4(0.0h));
    result += half4x4(0.14906375h, 0.030001195h, -0.10338215h, 0.0662968h, -0.161953h, -0.13682815h, 0.09563142h, 0.009514228h, -0.009491218h, 0.06737101h, -0.1393389h, 0.15231515h, -0.073147796h, 0.00767062h, 0.028675212h, 0.014213088h) * max(-s8, half4(0.0h));
    result += half4(0.018736731h, -0.0026039074h, 0.050130025h, -0.055364225h);
    outTex.write(result, gid);
}

// Anime4K-v3.2-Upscale-CNN-x2-(S)-Conv-4x3x3x8
kernel void anime4k_upscale_s_3(
    texture2d<half, access::sample> conv_2 [[texture(0)]],
    texture2d<half, access::write> outTex [[texture(1)]],
    uint2 gid [[thread_position_in_grid]]
) {
    const float2 pos = pixelCenter(outTex, gid);
    const float2 d = 1.0f / textureSize(conv_2);
    const half4 s0 = conv_2.sample(linearClamp, pos + d * float2(-1.0f, -1.0f));
    const half4 s1 = conv_2.sample(linearClamp, pos + d * float2(-1.0f, 0.0f));
    const half4 s2 = conv_2.sample(linearClamp, pos + d * float2(-1.0f, 1.0f));
    const half4 s3 = conv_2.sample(linearClamp, pos + d * float2(0.0f, -1.0f));
    const half4 s4 = conv_2.sample(linearClamp, pos);
    const half4 s5 = conv_2.sample(linearClamp, pos + d * float2(0.0f, 1.0f));
    const half4 s6 = conv_2.sample(linearClamp, pos + d * float2(1.0f, -1.0f));
    const half4 s7 = conv_2.sample(linearClamp, pos + d * float2(1.0f, 0.0f));
    const half4 s8 = conv_2.sample(linearClamp, pos + d * float2(1.0f, 1.0f));
    half4 result = half4x4(0.019100675h, -0.014241565h, 0.004667036h, -0.03865062h, 0.106731094h, 0.026099661h, 0.014594411h, -0.011881356h, 0.0040967264h, -0.004626336h, 0.006469508h, 0.010875305h, -0.033909045h, -0.085905954h, 0.07861378h, 0.019452631h) * max(s0, half4(0.0h));
    result += half4x4(0.20777655h, -0.060354974h, 0.0023840065h, -0.064121604h, -0.17397617h, 0.019293457h, -0.09707183h, 0.080641985h, 0.01025124h, -0.017382381h, 0.008661793h, -0.010995665h, 0.21943407h, -0.115574986h, 0.14471593h, -0.068836235h) * max(s1, half4(0.0h));
    result += half4x4(0.057942886h, -0.06311754h, 0.2253396h, -0.04159292h, -0.020731755h, 0.007877151h, 0.041525815h, 0.025278691h, 0.03041967h, -0.025137542h, 0.024364179h, -0.024543528h, 0.029438615h, -0.015506873h, 0.081686h, -0.07812221h) * max(s2, half4(0.0h));
    result += half4x4(0.054237515h, 0.0676094h, -0.0047708177h, 0.0043467237h, -0.10032304h, -0.020498628h, 0.04240586h, 0.07272254h, 0.0784221h, 0.017945962h, -0.022310399h, -0.013134622h, 0.015638694h, -0.10001543h, 0.1043031h, 0.05898838h) * max(s3, half4(0.0h));
    result += half4x4(-0.021652509h, 0.35796642h, 0.059497777h, 0.23948468h, 0.15454951h, -0.10017235h, -0.19072174h, -0.44812536h, -0.03974552h, 0.04529369h, 0.22207436h, 0.026222564h, -0.09705454h, 0.5623026h, -0.3354105h, -0.017278556h) * max(s4, half4(0.0h));
    result += half4x4(-0.053682446h, -0.03411237h, -0.09399936h, 0.15128824h, -0.07463h, -0.042020727h, 0.0031783928h, 0.13481957h, -0.07731454h, 0.044114403h, -0.23085599h, 0.060444202h, -0.15015422h, 0.0018040676h, -0.18684982h, 0.2812511h) * max(s5, half4(0.0h));
    result += half4x4(0.0029329916h, 0.001596018h, 0.0007512241h, 0.016544111h, -0.04876942h, -0.05272409h, 0.037884697h, 0.049948208h, 0.015518177h, 0.11368592h, -0.03815777h, -0.013149978h, -0.027638039h, 0.107719295h, -0.04115787h, 0.02745414h) * max(s6, half4(0.0h));
    result += half4x4(0.016691081h, 0.010204119h, 0.04078854h, 0.01613337h, 0.03325829h, 0.0114824055h, -0.017286912h, -0.07284126h, -0.110984206h, -0.21041764h, 0.0089543555h, 0.18986733h, 0.01537506h, -0.2059135h, 0.029074017h, 0.013117443h) * max(s7, half4(0.0h));
    result += half4x4(0.013965926h, 0.029871881h, 0.0034499036h, -0.011343668h, 0.022120327h, -0.0068748263h, 0.009324342h, -0.039081004h, 0.08032371h, 0.050809264h, 0.035050742h, -0.2032847h, 0.06305391h, -0.021958945h, 0.038569167h, -0.22465245h) * max(s8, half4(0.0h));
    result += half4x4(0.046307724h, -0.012419472h, 0.007673863h, -0.042344846h, 0.011042414h, 0.016994251h, -0.018166406h, -0.016955731h, -0.13240299h, 0.01768431h, -0.027607648h, 0.0699927h, -0.02840628h, 0.004414203h, 0.0049618417h, 0.011084679h) * max(-s0, half4(0.0h));
    result += half4x4(-0.119954154h, -0.007455482h, -0.031108133h, -0.009946449h, 0.0077065965h, 0.01660345h, 0.032943666h, 0.016376585h, 0.10273124h, 0.1556573h, -0.24643841h, 0.107307844h, -0.068235755h, 0.0561896h, -0.0104672015h, 0.042693343h) * max(-s1, half4(0.0h));
    result += half4x4(-0.01634601h, 0.04195375h, -0.10401894h, 0.047641944h, -0.034602515h, -0.0034419263h, -0.010457858h, 0.015194475h, -0.03962551h, -0.030031368h, 0.16036317h, 0.019283568h, -0.05877721h, 0.016504882h, -0.15523468h, 0.018161612h) * max(-s2, half4(0.0h));
    result += half4x4(-0.08083991h, 0.0024665035h, -0.049373373h, 0.030371357h, 0.0113322195h, -0.014676956h, 0.011646689h, -0.01142667h, 0.124930486h, 0.06625774h, -0.045840867h, -0.009693036h, -0.012649251h, -0.07388084h, 0.008790075h, 0.0013844534h) * max(-s3, half4(0.0h));
    result += half4x4(-0.33941835h, -0.2763476h, -0.118311435h, -0.063535266h, 0.20936015h, 0.13731301h, 0.13443594h, 0.07464433h, 0.059650812h, -0.36973104h, 0.16444235h, -0.37082872h, 0.06432777h, -0.18283032h, -0.044489607h, -0.13895285h) * max(-s4, half4(0.0h));
    result += half4x4(0.13533665h, 0.08268915h, -0.03675727h, -0.14348659h, 0.0186255h, -0.05051692h, 0.056702953h, 0.0061717895h, 0.047663026h, -0.088188455h, 0.23254345h, -0.014015464h, 0.08400204h, -0.0073777726h, 0.2202068h, -0.12366078h) * max(-s5, half4(0.0h));
    result += half4x4(0.04361004h, 0.046543695h, 0.0064863074h, -0.03358146h, -0.022602187h, 0.018138997h, -0.011071864h, 0.010244091h, -0.019814799h, -0.17250171h, 0.040823266h, -0.040131986h, 0.010125854h, 0.020660749h, 0.0020435036h, -0.010819304h) * max(-s6, half4(0.0h));
    result += half4x4(-0.004810193h, -0.11286074h, 0.051985834h, 0.04788631h, -0.023950428h, 0.036145125h, -0.038203828h, 0.052401308h, 0.022986965h, 0.26420745h, -0.06076917h, -0.09252999h, 0.03164547h, 0.15652153h, -0.037934h, -0.0035418556h) * max(-s7, half4(0.0h));
    result += half4x4(0.03358366h, -0.005219482h, 0.007060882h, -0.06569114h, -0.02941682h, 0.00966056h, -0.0153679885h, 0.019905418h, -0.107232265h, -0.03405676h, -0.044340115h, 0.26892832h, -0.04723829h, -0.02589829h, 0.004563232h, 0.19318114h) * max(-s8, half4(0.0h));
    result += half4(-0.00346731h, -0.0046263863h, -0.004627155h, -0.0057769152h);
    outTex.write(result, gid);
}

// Anime4K-v3.2-Upscale-CNN-x2-(S)-Depth-to-Space
kernel void anime4k_upscale_s_4(
    texture2d<half, access::sample> mainTex [[texture(0)]],
    texture2d<half, access::sample> conv_last [[texture(1)]],
    texture2d<half, access::write> outTex [[texture(2)]],
    uint2 gid [[thread_position_in_grid]]
) {
    const float2 pos = pixelCenter(outTex, gid);
    const float2 size = textureSize(conv_last);
    const float2 f = fract(pos * size);
    const int2 i = int2(f * 2.0f);
    const float2 at = (float2(0.5f) - f) / size + pos;
    const half c0 = conv_last.sample(linearClamp, at)[i.y * 2 + i.x];
    const half c1 = c0;
    const half c2 = c1;
    const half c3 = c2;
    outTex.write(half4(c0, c1, c2, c3) + mainTex.sample(linearClamp, pos), gid);
}

// Anime4K-v3.2-Upscale-Denoise-CNN-x2-(M)-Conv-4x3x3x3
kernel void anime4k_denoise_m_0(
    texture2d<half, access::sample> mainTex [[texture(0)]],
    texture2d<half, access::write> outTex [[texture(1)]],
    uint2 gid [[thread_position_in_grid]]
) {
    const float2 pos = pixelCenter(outTex, gid);
    const float2 d = 1.0f / textureSize(mainTex);
    const half4 s0 = mainTex.sample(linearClamp, pos + d * float2(-1.0f, -1.0f));
    const half4 s1 = mainTex.sample(linearClamp, pos + d * float2(-1.0f, 0.0f));
    const half4 s2 = mainTex.sample(linearClamp, pos + d * float2(-1.0f, 1.0f));
    const half4 s3 = mainTex.sample(linearClamp, pos + d * float2(0.0f, -1.0f));
    const half4 s4 = mainTex.sample(linearClamp, pos);
    const half4 s5 = mainTex.sample(linearClamp, pos + d * float2(0.0f, 1.0f));
    const half4 s6 = mainTex.sample(linearClamp, pos + d * float2(1.0f, -1.0f));
    const half4 s7 = mainTex.sample(linearClamp, pos + d * float2(1.0f, 0.0f));
    const half4 s8 = mainTex.sample(linearClamp, pos + d * float2(1.0f, 1.0f));
    half4 result = half4x4(-0.029052526h, 0.059789784h, -0.024398074h, 0.06907132h, 0.18920785h, -0.12923062h, 0.0766382h, -0.12048348h, -0.017786544h, 0.06251133h, -0.068393864h, 0.056690093h, 0.0h, 0.0h, 0.0h, 0.0h) * s0;
    result += half4x4(0.14032267h, -0.077691495h, -0.009036259h, -0.13049065h, 0.20954624h, 0.023231741h, -0.2759354h, 0.49927905h, 0.039609738h, -0.092625424h, 0.09426452h, -0.2246486h, 0.0h, 0.0h, 0.0h, 0.0h) * s1;
    result += half4x4(-0.023119625h, 0.046549924h, 0.073033765h, 0.03727065h, 0.04498207h, 0.024455868h, 0.17602317h, -0.3150503h, 0.019985953h, 0.03670126h, 0.0071220254h, 0.107966185h, 0.0h, 0.0h, 0.0h, 0.0h) * s2;
    result += half4x4(0.111121014h, -0.084099665h, 0.12595509h, -0.048271902h, -0.007799661h, 0.04831373h, 0.11868961h, 0.11607051h, 0.05169621h, -0.050569464h, 0.120362274h, 0.034607537h, 0.0h, 0.0h, 0.0h, 0.0h) * s3;
    result += half4x4(-0.41167754h, -0.44940078h, 0.35485214h, 0.58048695h, -1.0151424h, -0.70137614h, 0.38405335h, 0.37337455h, -0.096364655h, -0.14538667h, 0.17917591h, 0.32259464h, 0.0h, 0.0h, 0.0h, 0.0h) * s4;
    result += half4x4(0.06378494h, -0.040756933h, -0.4773648h, -0.47702238h, 0.1803328h, -0.21388084h, -0.5509359h, -0.6491179h, -0.048081584h, -0.0025129975h, -0.28561604h, -0.22229671h, 0.0h, 0.0h, 0.0h, 0.0h) * s5;
    result += half4x4(-0.037024107h, 0.016497454h, -0.05315267h, -0.023392007h, 0.1840294h, 0.12675077h, 0.037417043h, -0.022394283h, -0.028192522h, -0.016344562h, -0.07269005h, -0.04747136h, 0.0h, 0.0h, 0.0h, 0.0h) * s6;
    result += half4x4(0.039480202h, 0.5577544h, -0.117326505h, 0.06622856h, -0.038784727h, 0.65673745h, -0.109742545h, 0.22294083h, 0.00038519394h, 0.24552485h, -0.07008514h, 0.00029412706h, 0.0h, 0.0h, 0.0h, 0.0h) * s7;
    result += half4x4(-0.009279719h, -0.031882852h, 0.14124188h, -0.0759899h, -0.024016602h, 0.15252088h, 0.13614258h, -0.09961189h, 0.05446014h, -0.03827061h, 0.11210173h, -0.028823104h, 0.0h, 0.0h, 0.0h, 0.0h) * s8;
    result += half4(0.012836382h, -0.0062823873h, -0.03165346h, -0.0017501811h);
    outTex.write(result, gid);
}

// Anime4K-v3.2-Upscale-Denoise-CNN-x2-(M)-Conv-4x3x3x8
kernel void anime4k_denoise_m_1(
    texture2d<half, access::sample> conv [[texture(0)]],
    texture2d<half, access::write> outTex [[texture(1)]],
    uint2 gid [[thread_position_in_grid]]
) {
    const float2 pos = pixelCenter(outTex, gid);
    const float2 d = 1.0f / textureSize(conv);
    const half4 s0 = conv.sample(linearClamp, pos + d * float2(-1.0f, -1.0f));
    const half4 s1 = conv.sample(linearClamp, pos + d * float2(-1.0f, 0.0f));
    const half4 s2 = conv.sample(linearClamp, pos + d * float2(-1.0f, 1.0f));
    const half4 s3 = conv.sample(linearClamp, pos + d * float2(0.0f, -1.0f));
    const half4 s4 = conv.sample(linearClamp, pos);
    const half4 s5 = conv.sample(linearClamp, pos + d * float2(0.0f, 1.0f));
    const half4 s6 = conv.sample(linearClamp, pos + d * float2(1.0f, -1.0f));
    const half4 s7 = conv.sample(linearClamp, pos + d * float2(1.0f, 0.0f));
    const half4 s8 = conv.sample(linearClamp, pos + d * float2(1.0f, 1.0f));
    half4 result = half4x4(-0.06215308h, -0.054471835h, 0.1285146h, 0.037585296h, -0.14467795h, 0.0057610427h, 0.006528968h, 0.18607244h, 0.03762581h, -0.121003255h, 0.0827445h, 0.076479666h, 0.07540097h, 0.16371846h, -0.18786757h, -0.12048073h) * max(s0, half4(0.0h));
    result += half4x4(-0.11520603h, -0.22384967h, 0.0970881h, 0.045122143h, -0.40358877h, 0.12487416h, -0.4489702h, 0.04854906h, -0.08240888h, -0.0058777514h, 0.19108902h, 0.042189106h, -0.07843178h, 0.0012592699h, -0.11303816h, -0.1118517h) * max(s1, half4(0.0h));
    result += half4x4(0.29387334h, 0.08150406h, -0.06009834h, 0.07054583h, -0.146034h, 0.04053809h, 0.23284695h, -0.08233496h, 0.0957811h, 0.20221621h, 0.13570721h, -0.081069246h, -0.031743366h, -0.038912926h, -0.059060514h, 0.05190416h) * max(s2, half4(0.0h));
    result += half4x4(0.18404631h, -0.034244366h, -0.13406059h, 0.2242061h, -0.23668705h, -0.10359684h, -0.09689738h, -0.04932347h, -0.0020525968h, 0.15236467h, -0.2634303h, -0.029878438h, 0.3283669h, 0.09891668h, -0.46656898h, -0.03271751h) * max(s3, half4(0.0h));
    result += half4x4(-0.1824976h, -1.0545974h, 0.93027455h, -0.13887188h, 0.3128633h, -0.2734884h, -0.831517h, -0.18065166h, -0.2119423h, 0.19241124h, -0.13313763h, -0.10523897h, 0.2675327h, -0.06853148h, 0.007885104h, 0.26000848h) * max(s4, half4(0.0h));
    result += half4x4(-0.18109167h, -0.019768981h, -0.14131357h, -0.3181756h, 0.22158594h, 0.1431138h, -0.12970252h, -0.011459096h, -0.03742945h, 0.2316056h, -0.054623842h, -0.09360549h, 0.10176328h, -0.108150974h, 0.122787155h, 0.07614884h) * max(s5, half4(0.0h));
    result += half4x4(-0.02370754h, -0.10264054h, 0.030659392h, 0.056694325h, 0.034085h, -0.0538203h, 0.09111551h, 0.0063995267h, 0.0835243h, -0.06623529h, 0.20924146h, 0.09457414h, 0.27925664h, 0.049511474h, -0.22062886h, 0.03312504h) * max(s6, half4(0.0h));
    result += half4x4(0.17009354h, 0.34391564h, -0.1680695h, -0.051450633h, -0.044037253h, -0.1412577h, 0.01097572h, -0.049040757h, 0.104024716h, -0.34571946h, 0.5213214h, -0.17010914h, -0.016452854h, 0.3303069h, -0.22249438h, 0.23866816h) * max(s7, half4(0.0h));
    result += half4x4(0.20491506h, 0.20098424h, 0.015425732h, -0.033999693h, -0.0111842435h, 0.09945295h, -0.025766203h, 0.17068656h, 0.049262784h, 0.0077788536h, 0.068585835h, 0.19229786h, -0.013048818h, 0.04877973h, 0.024053875h, -0.06846659h) * max(s8, half4(0.0h));
    result += half4x4(0.14208305h, 0.09790381h, -0.008420949h, -0.016165754h, 0.02445528h, 0.08700781h, 0.046639573h, -0.22105917h, -0.08529265h, 0.06606378h, 0.0947481h, 0.08149193h, -0.0959293h, -0.037756894h, -0.008136973h, 0.046241503h) * max(-s0, half4(0.0h));
    result += half4x4(0.2577669h, 0.13766493h, 0.021107635h, 0.018978242h, 0.452542h, 0.25566816h, -0.68909633h, 0.03804329h, 0.06771752h, 0.07894156h, 0.22501312h, -0.047511246h, 0.00040517355h, -0.0202232h, -0.27541754h, -0.040150844h) * max(-s1, half4(0.0h));
    result += half4x4(-0.30176973h, -0.15739526h, -0.038548045h, -0.07003333h, 0.32053417h, 0.025467036h, -0.044913124h, 0.20454903h, 0.12475206h, -0.03966162h, 0.07139637h, 0.12101497h, -0.10777517h, -0.062379625h, 0.06598757h, -0.14795317h) * max(-s2, half4(0.0h));
    result += half4x4(0.12068516h, 0.0026514034h, -0.055378057h, -0.0976728h, 0.15887645h, 0.15590422h, 0.076294206h, -0.15417404h, -0.16548084h, -0.18422292h, -0.1670212h, 0.041155312h, -0.11765263h, 0.16991171h, -0.21535093h, 0.01542368h) * max(-s3, half4(0.0h));
    result += half4x4(-0.37845853h, 0.5732961h, 0.114283465h, 0.14638355h, -0.109194644h, 0.087304994h, -0.15938401h, 0.58242995h, -0.025850652h, 0.02730721h, -0.48582682h, -0.2547883h, 0.1899583h, 0.24296008h, -0.8162976h, 0.018036429h) * max(-s4, half4(0.0h));
    result += half4x4(0.1633212h, -0.117295206h, 0.021892091h, 0.07762347h, -0.09726402h, -0.1364192h, 0.10752197h, 0.42020246h, 0.06665656h, -0.10822656h, 0.1337331h, 0.0552859h, 0.04700212h, 0.108017646h, -0.2009353h, -0.0435288h) * max(-s5, half4(0.0h));
    result += half4x4(-0.045603696h, 0.05774526h, -0.0071174325h, 0.24119262h, -0.06899063h, 0.016012343h, 0.009982042h, -0.19038968h, -0.17796072h, -0.12510185h, 0.22739507h, -0.1805478h, -0.100294635h, 0.017557602h, 0.039842658h, 0.13116726h) * max(-s6, half4(0.0h));
    result += half4x4(0.0131523665h, -0.20472725h, 0.121814765h, -0.17769355h, 0.097669855h, 0.09648846h, -0.072887406h, 0.22992326h, -0.019087939h, 0.35375193h, -0.057155706h, 0.17699116h, 0.030690158h, -0.423475h, 0.03703492h, -0.03429164h) * max(-s7, half4(0.0h));
    result += half4x4(-0.12143413h, -0.018402342h, 0.04536776h, -0.12743106h, 0.03355068h, -0.09694192h, 0.09913357h, -0.036602203h, 0.11038047h, 0.13236065h, 0.12966877h, -0.10163848h, 0.0030612876h, -0.116145626h, 0.045318183h, 0.11492169h) * max(-s8, half4(0.0h));
    result += half4(0.05657016h, -0.04848861h, 0.10297782h, -0.0076417355h);
    outTex.write(result, gid);
}

// Anime4K-v3.2-Upscale-Denoise-CNN-x2-(M)-Conv-4x3x3x8
kernel void anime4k_denoise_m_2(
    texture2d<half, access::sample> conv_1 [[texture(0)]],
    texture2d<half, access::write> outTex [[texture(1)]],
    uint2 gid [[thread_position_in_grid]]
) {
    const float2 pos = pixelCenter(outTex, gid);
    const float2 d = 1.0f / textureSize(conv_1);
    const half4 s0 = conv_1.sample(linearClamp, pos + d * float2(-1.0f, -1.0f));
    const half4 s1 = conv_1.sample(linearClamp, pos + d * float2(-1.0f, 0.0f));
    const half4 s2 = conv_1.sample(linearClamp, pos + d * float2(-1.0f, 1.0f));
    const half4 s3 = conv_1.sample(linearClamp, pos + d * float2(0.0f, -1.0f));
    const half4 s4 = conv_1.sample(linearClamp, pos);
    const half4 s5 = conv_1.sample(linearClamp, pos + d * float2(0.0f, 1.0f));
    const half4 s6 = conv_1.sample(linearClamp, pos + d * float2(1.0f, -1.0f));
    const half4 s7 = conv_1.sample(linearClamp, pos + d * float2(1.0f, 0.0f));
    const half4 s8 = conv_1.sample(linearClamp, pos + d * float2(1.0f, 1.0f));
    half4 result = half4x4(-0.088122115h, -0.009916053h, -0.124469265h, -0.032139737h, -0.13709281h, 0.09177288h, -0.06794775h, -0.03962873h, 0.17613642h, -0.11064388h, 0.2531882h, -0.3817648h, -0.1172188h, -0.042132895h, -0.098772734h, -0.114560865h) * max(s0, half4(0.0h));
    result += half4x4(0.18876404h, -0.14613804h, 0.23869626h, 0.06580185h, -0.13533239h, 0.25754455h, -0.29734856h, 0.028218834h, -0.39304733h, -0.14716247h, 0.19408274h, -0.18518063h, -0.31482637h, -0.1508887h, -0.3841371h, 0.021975968h) * max(s1, half4(0.0h));
    result += half4x4(-0.22316615h, -0.0923483h, 0.16932568h, -0.13138154h, 0.139829h, 0.010975908h, -0.0587337h, -0.054484393h, -0.13758336h, -0.030077504h, -0.050642505h, -0.14933856h, -0.040563874h, -0.030220931h, 0.2867556h, 0.17022403h) * max(s2, half4(0.0h));
    result += half4x4(0.12611523h, -0.07087836h, 0.08281469h, 0.024588918h, -0.023549056h, -0.13102995h, 0.17571726h, 0.0740372h, -0.3167631h, 0.17491543h, 0.4459055h, -0.4687942h, -0.19755729h, 0.03723031h, -0.06757113h, 0.03502462h) * max(s3, half4(0.0h));
    result += half4x4(0.12098187h, 0.12341856h, -0.061940372h, 0.7251308h, 0.055730965h, -0.5169302h, 0.37959704h, -0.08753306h, -0.45700142h, -0.4960699h, 0.1690022h, -0.40233734h, 0.0262836h, -0.13345262h, 0.11002605h, -0.16773209h) * max(s4, half4(0.0h));
    result += half4x4(-0.20428565h, 0.117523015h, -0.044863444h, -0.1770644h, 0.22925h, 0.029694336h, -0.23891294h, 0.039587863h, -0.11235541h, -0.23890465h, 0.037618574h, -0.039127905h, 0.14058869h, 0.020599412h, -0.074353516h, 0.12343045h) * max(s5, half4(0.0h));
    result += half4x4(-0.04680316h, -0.049870726h, 0.06975308h, -0.21486782h, -0.08177838h, 0.09760846h, -0.031408366h, 0.13881667h, -0.14650045h, 0.29182404h, -0.080848776h, -0.25525567h, 0.018876432h, -0.015662232h, -0.016014043h, -0.08435915h) * max(s6, half4(0.0h));
    result += half4x4(-0.100864016h, -0.24647528h, -0.007994345h, 0.13047779h, 0.14746517h, 0.25517163h, 0.054900885h, -0.07251866h, -0.29500577h, -0.03758923h, 0.05514366h, -0.058372885h, -0.03055354h, -0.062586576h, 0.017739896h, 0.08644674h) * max(s7, half4(0.0h));
    result += half4x4(-0.029502464h, -0.08905223h, 0.0047584837h, -0.09646073h, 0.044714086h, 0.15522493h, -0.070930906h, -0.026954453h, 0.057949875h, -0.017211404h, -0.00566463h, -0.0050975676h, 0.0050182147h, -0.010722001h, 0.011812942h, -0.04698445h) * max(s8, half4(0.0h));
    result += half4x4(0.18863353h, -0.11575336h, 0.26541254h, -0.15280409h, 0.14376h, -0.05783716h, 0.08554402h, 0.27605456h, 0.004611954h, 0.074173525h, -0.07963756h, 0.082979314h, 0.099553905h, -0.06539344h, 0.4330784h, 0.07996894h) * max(-s0, half4(0.0h));
    result += half4x4(-0.31001288h, 0.035875235h, 0.049856357h, -0.09614268h, 0.23397788h, -0.12425775h, 0.45108303h, 0.27973723h, 0.0753222h, 0.11388394h, -0.043821793h, -0.05610102h, -0.06536777h, 0.009822641h, 0.7956708h, -0.05798737h) * max(-s1, half4(0.0h));
    result += half4x4(0.19827974h, 0.010130333h, -0.13153136h, 0.11593003h, -0.15762039h, -0.0040722084h, 0.20404483h, 0.28999883h, 0.08152756h, 0.07773477h, 0.019730574h, 0.0123460535h, -0.034676805h, -0.19133334h, 0.01860159h, -0.12945038h) * max(-s2, half4(0.0h));
    result += half4x4(-0.1861255h, 0.039945368h, 0.28345293h, -0.17425321h, 0.36748698h, 0.03729066h, -0.35957313h, 0.11234573h, -0.07122196h, 0.012845119h, -0.09049443h, 0.10106711h, 0.07425845h, -0.14626606h, 0.46169114h, -0.2652126h) * max(-s3, half4(0.0h));
    result += half4x4(-0.6222811h, -0.08538015h, 0.023319554h, -0.7206892h, -0.33495513h, 0.2960924h, -0.033479776h, -0.29255456h, 0.29802337h, 0.47570458h, 0.012769826h, 0.19874385h, -0.25652033h, -0.4018595h, 0.3055839h, 0.1881051h) * max(-s4, half4(0.0h));
    result += half4x4(0.32152474h, 0.0024920676h, -0.113435976h, 0.14440896h, -0.287736h, 0.0251382h, 0.28160754h, 0.02769615h, 0.067614004h, 0.0832741h, -0.095353454h, -0.19792004h, -0.40394694h, -0.24224225h, 0.3224996h, 0.030300485h) * max(-s5, half4(0.0h));
    result += half4x4(0.0045148246h, -0.04621849h, -0.026470715h, 0.0588576h, 0.14559188h, 0.037437905h, -0.13778603h, 0.08173416h, 0.033548757h, -0.015654223h, 0.15016593h, 0.07761835h, -0.016546778h, 0.02640291h, 0.112717085h, 0.020371364h) * max(-s6, half4(0.0h));
    result += half4x4(0.114227325h, -0.0405595h, -0.11662477h, 0.014747093h, 0.11170598h, 0.58740836h, -0.27560827h, -0.1848705h, -0.02491223h, -0.15605451h, 0.0028677192h, -0.11290364h, -0.12331832h, -0.3191161h, 0.3505101h, 0.15236251h) * max(-s7, half4(0.0h));
    result += half4x4(0.21131381h, 0.13965495h, -0.103683874h, 0.26049778h, -0.010777816h, 0.015093082h, 0.13207617h, 0.14064828h, -0.007847294h, 0.025702007h, -0.082993574h, -0.04923462h, -0.052900862h, -0.006775377h, 0.1432969h, 0.09598549h) * max(-s8, half4(0.0h));
    result += half4(0.08015534h, 0.10264796h, -0.031173404h, 0.21282151h);
    outTex.write(result, gid);
}

// Anime4K-v3.2-Upscale-Denoise-CNN-x2-(M)-Conv-4x3x3x8
kernel void anime4k_denoise_m_3(
    texture2d<half, access::sample> conv_2 [[texture(0)]],
    texture2d<half, access::write> outTex [[texture(1)]],
    uint2 gid [[thread_position_in_grid]]
) {
    const float2 pos = pixelCenter(outTex, gid);
    const float2 d = 1.0f / textureSize(conv_2);
    const half4 s0 = conv_2.sample(linearClamp, pos + d * float2(-1.0f, -1.0f));
    const half4 s1 = conv_2.sample(linearClamp, pos + d * float2(-1.0f, 0.0f));
    const half4 s2 = conv_2.sample(linearClamp, pos + d * float2(-1.0f, 1.0f));
    const half4 s3 = conv_2.sample(linearClamp, pos + d * float2(0.0f, -1.0f));
    const half4 s4 = conv_2.sample(linearClamp, pos);
    const half4 s5 = conv_2.sample(linearClamp, pos + d * float2(0.0f, 1.0f));
    const half4 s6 = conv_2.sample(linearClamp, pos + d * float2(1.0f, -1.0f));
    const half4 s7 = conv_2.sample(linearClamp, pos + d * float2(1.0f, 0.0f));
    const half4 s8 = conv_2.sample(linearClamp, pos + d * float2(1.0f, 1.0f));
    half4 result = half4x4(-0.13262276h, 0.18682314h, -0.1433667h, -0.0061677806h, -0.15057871h, -0.15389217h, 0.40721065h, -0.082456455h, 0.028175479h, -0.06136406h, 0.13517159h, -0.0066659097h, -0.03311807h, -0.056219388h, 0.066265404h, -0.017012158h) * max(s0, half4(0.0h));
    result += half4x4(0.0652481h, -0.02717338h, -0.17586891h, -0.1458622h, 0.37166637h, -0.13651049h, -0.095090784h, 0.1450258h, -0.08856753h, -0.029000161h, -0.11024598h, 0.14231622h, 0.027118085h, 0.060637098h, -0.028174674h, 0.020973917h) * max(s1, half4(0.0h));
    result += half4x4(0.17137158h, 0.015818363h, -0.1761587h, -0.07798954h, -0.22039492h, -0.08250406h, 0.15350278h, 0.05466543h, 0.07231244h, 0.124937475h, -0.14530692h, -0.036220204h, -0.20202135h, 0.16154502h, -0.1472417h, 0.045183204h) * max(s2, half4(0.0h));
    result += half4x4(-0.06751513h, 0.3630837h, -0.23374555h, -0.17641832h, 0.23866339h, -0.12625019h, 0.14955078h, 0.3757683h, 0.25546572h, -0.0009440543h, -0.029705383h, 0.12500505h, 0.039303612h, 0.02745342h, 0.06280759h, -0.027673393h) * max(s3, half4(0.0h));
    result += half4x4(-0.40253955h, 0.5532656h, 0.15580782h, 0.23305601h, 0.04307387h, -0.37548792h, 0.021682428h, -0.14554474h, -0.44655007h, 0.12335231h, 0.22693188h, -0.19185324h, -0.39905196h, -0.36661598h, 0.34626722h, 0.3220371h) * max(s4, half4(0.0h));
    result += half4x4(0.13051705h, -0.051269528h, 0.027860573h, 0.12866034h, 0.095374286h, 0.0072371624h, 0.06641015h, -0.040609945h, 0.14411138h, 0.03813084h, 0.024812538h, -0.069997884h, -0.2398024h, 0.16384888h, 0.004522481h, -0.2734798h) * max(s5, half4(0.0h));
    result += half4x4(-0.048976544h, 0.36923414h, -0.23769425h, -0.02964149h, 0.13426293h, -0.070416726h, -0.036279447h, 0.21007125h, -0.0062456504h, 0.12307804h, -0.18920022h, 0.016429992h, 0.091225415h, -0.00714184h, -0.079064h, 0.050525308h) * max(s6, half4(0.0h));
    result += half4x4(0.007005748h, -0.1929285h, -0.27960134h, -0.014070343h, -0.012031938h, -0.21320626h, 0.22591045h, 0.06750757h, 0.038049847h, -0.08933499h, 0.15640227h, 0.36653376h, 0.11274315h, 0.0015512784h, -0.14319079h, -0.41117874h) * max(s7, half4(0.0h));
    result += half4x4(0.039254356h, 0.04123307h, -0.14476523h, 0.19676228h, -0.1746638h, 0.068685316h, 0.19318552h, -0.007086376h, -0.08810745h, 0.041937724h, 0.1393943h, 0.27539206h, -0.08331265h, 0.043064818h, -0.02783017h, -0.13006629h) * max(s8, half4(0.0h));
    result += half4x4(0.18761271h, -0.009960496h, -0.18572417h, 0.010640895h, 0.10240658h, 0.036137953h, -0.109363064h, 0.05820501h, -0.04092678h, 0.11809751h, -0.11843415h, 0.11893309h, -0.06356792h, 0.1509876h, -0.12252014h, -0.0070098704h) * max(-s0, half4(0.0h));
    result += half4x4(-0.0012312894h, 0.038436964h, -0.046054237h, 0.04859312h, -0.4190657h, 0.2529927h, 0.23133701h, -0.00065297337h, -0.039581586h, 0.00905735h, 0.16532114h, -0.12568031h, 0.17818217h, -0.28053075h, 0.38509414h, -0.03763847h) * max(-s1, half4(0.0h));
    result += half4x4(-0.0897875h, 0.063593514h, 0.07660054h, 0.12268424h, 0.21554653h, -0.1025501h, 0.2557211h, 0.04492533h, 0.10992355h, -0.035215836h, -0.009733763h, -0.02165148h, 0.08618596h, -0.19276536h, 0.18174514h, -0.18021213h) * max(-s2, half4(0.0h));
    result += half4x4(-0.002999377h, -0.12630916h, -0.030010369h, -0.2676409h, -0.20229307h, 0.15253967h, -0.12200155h, -0.1552754h, -0.16193017h, 0.10819683h, 0.10696224h, -0.1920264h, -0.29354608h, -0.32021165h, 0.08644405h, -0.16153689h) * max(-s3, half4(0.0h));
    result += half4x4(0.49931613h, -0.3669461h, -0.49107462h, -0.3654748h, 0.32047966h, 0.03246311h, -0.06424334h, 0.009108802h, 0.2367612h, -0.46587244h, 0.16957493h, 0.3237888h, 0.93676794h, 0.01834384h, -0.9349752h, -0.04654371h) * max(-s4, half4(0.0h));
    result += half4x4(-0.112562165h, 0.006074484h, -0.12288025h, -0.08560263h, 0.25336134h, 0.025205871h, 0.25063732h, 0.12370882h, -0.40429187h, 0.12992847h, -0.2816234h, 0.08179623h, 0.27197668h, 0.066299304h, -0.12988937h, 0.16257611h) * max(-s5, half4(0.0h));
    result += half4x4(0.047864527h, -0.05821779h, -0.06311128h, -0.0065775234h, -0.065763995h, 0.014864688h, 0.09148591h, -0.25059348h, 0.008846306h, -0.22123712h, 0.4062609h, -0.100248575h, -0.50293785h, -0.13373566h, 0.21480446h, -0.0841981h) * max(-s6, half4(0.0h));
    result += half4x4(0.19313097h, -0.061253734h, -0.1801314h, -0.20178059h, -0.039574936h, 0.08167749h, 0.010974997h, 0.069656976h, -0.13193963h, 0.35555324h, 0.62686867h, -0.28656846h, -0.27831817h, -0.0040086447h, 0.4031064h, 0.47767937h) * max(-s7, half4(0.0h));
    result += half4x4(0.15396428h, 0.069321476h, -0.15190981h, -0.24133344h, 0.106151104h, -0.11271092h, 0.06878746h, 0.14279713h, -0.02006402h, -0.36284852h, -0.00926688h, -0.39887694h, -0.20926239h, -0.021860912h, 0.07588468h, 0.2620174h) * max(-s8, half4(0.0h));
    result += half4(-0.0073282495h, -0.040352557h, -0.063710704h, 0.07255652h);
    outTex.write(result, gid);
}

// Anime4K-v3.2-Upscale-Denoise-CNN-x2-(M)-Conv-4x3x3x8
kernel void anime4k_denoise_m_4(
    texture2d<half, access::sample> conv_3 [[texture(0)]],
    texture2d<half, access::write> outTex [[texture(1)]],
    uint2 gid [[thread_position_in_grid]]
) {
    const float2 pos = pixelCenter(outTex, gid);
    const float2 d = 1.0f / textureSize(conv_3);
    const half4 s0 = conv_3.sample(linearClamp, pos + d * float2(-1.0f, -1.0f));
    const half4 s1 = conv_3.sample(linearClamp, pos + d * float2(-1.0f, 0.0f));
    const half4 s2 = conv_3.sample(linearClamp, pos + d * float2(-1.0f, 1.0f));
    const half4 s3 = conv_3.sample(linearClamp, pos + d * float2(0.0f, -1.0f));
    const half4 s4 = conv_3.sample(linearClamp, pos);
    const half4 s5 = conv_3.sample(linearClamp, pos + d * float2(0.0f, 1.0f));
    const half4 s6 = conv_3.sample(linearClamp, pos + d * float2(1.0f, -1.0f));
    const half4 s7 = conv_3.sample(linearClamp, pos + d * float2(1.0f, 0.0f));
    const half4 s8 = conv_3.sample(linearClamp, pos + d * float2(1.0f, 1.0f));
    half4 result = half4x4(-0.17903937h, -0.0014294779h, 0.1824805h, -0.19555633h, -0.0052551827h, -0.013796094h, 0.06358042h, 0.13301018h, 0.008874768h, 0.06605332h, 0.06117636h, 0.012946474h, 0.048656575h, 0.0060409275h, -0.0671362h, -0.06897735h) * max(s0, half4(0.0h));
    result += half4x4(-0.16098012h, 0.10772552h, -0.13175552h, -0.5299018h, 0.068713695h, -0.048258893h, -0.49698257h, 0.36581638h, 0.21755004h, -0.12125899h, -0.27382872h, -0.12268086h, 0.014334542h, 0.20573758h, 0.45879167h, -0.29648975h) * max(s1, half4(0.0h));
    result += half4x4(0.06860283h, -0.18047708h, 0.024707617h, 0.11900479h, 0.09474589h, -0.16559775h, -0.054095846h, -0.011377782h, -0.008733984h, 0.105020404h, -0.040116277h, -0.0022003972h, 0.1453799h, -0.032110006h, -0.018741792h, -0.12511599h) * max(s2, half4(0.0h));
    result += half4x4(0.20024729h, -0.01969923h, -0.026999667h, -0.39064395h, -0.14559332h, -0.11634086h, -0.13226044h, 0.11779975h, -0.08838282h, -0.0882447h, -0.23166943h, -0.15760234h, 0.030928904h, -0.032423917h, 0.20324136h, -0.19692755h) * max(s3, half4(0.0h));
    result += half4x4(0.49499384h, 0.7327846h, -0.6173799h, -0.53821295h, -0.15000962h, 0.11169762h, 0.6942423h, 0.07956513h, 0.06913002h, -0.19037646h, -0.19826908h, 0.68080276h, -0.2747096h, -0.15832238h, 0.47366706h, 0.090432756h) * max(s4, half4(0.0h));
    result += half4x4(-0.18274948h, 0.09204629h, 0.16644076h, 0.05641037h, 0.03328184h, -0.6218293h, 0.26432592h, -0.093742386h, 0.33038342h, -0.24853565h, -0.23683667h, -0.37430722h, -0.20684583h, -0.32283148h, -0.07633969h, -0.08765815h) * max(s5, half4(0.0h));
    result += half4x4(0.06821987h, 0.06395764h, -0.14685121h, -0.15894371h, -0.093540885h, 0.057568345h, -0.048376244h, -0.009256543h, -0.26325077h, -0.03193119h, -0.16857445h, -0.02404981h, 0.110593356h, 0.042911418h, 0.06626762h, -0.0312436h) * max(s6, half4(0.0h));
    result += half4x4(0.3108626h, 0.37123847h, -0.082249805h, -0.21339422h, -0.3756041h, -0.08518717h, -0.16853802h, 0.011641729h, -0.30096757h, 0.26942274h, -0.08990497h, -0.19451031h, 0.21974437h, -0.04231723h, 0.26160353h, -0.040834647h) * max(s7, half4(0.0h));
    result += half4x4(0.11795158h, 0.24436565h, 0.043223023h, -0.0159957h, -0.19689156h, 0.13223267h, -0.013983249h, 0.09437164h, -0.47648698h, -0.00082660443h, -0.085406005h, 0.10885898h, 0.104696035h, -0.053257108h, 0.024389362h, 0.0282572h) * max(s8, half4(0.0h));
    result += half4x4(0.032890156h, 0.0115719065h, -0.01898909h, -0.03034875h, -0.041037276h, -0.1026382h, 0.03337663h, 0.20108728h, -0.00023235095h, -0.018033072h, -0.028535927h, 0.07359915h, 0.075182244h, 0.02959868h, 0.15107772h, -0.09815672h) * max(-s0, half4(0.0h));
    result += half4x4(-0.004040557h, 0.06707476h, 0.039022792h, 0.52437925h, -0.08027356h, 0.040488366h, 0.035332825h, 0.07683081h, -0.03521227h, -0.081861034h, 0.090804815h, 0.10580108h, 0.20452882h, -0.58755285h, 0.04303056h, 0.41562977h) * max(-s1, half4(0.0h));
    result += half4x4(0.09290062h, 0.03495193h, 0.02347216h, -0.012873525h, -0.076936446h, 0.1453216h, -0.03742271h, -0.14174925h, -0.058219753h, 0.19095406h, 0.055627216h, 0.09437343h, -0.010424211h, -0.314692h, 0.3314579h, -0.053285643h) * max(-s2, half4(0.0h));
    result += half4x4(-0.053961687h, 0.1483992h, 0.042458896h, -0.1966439h, 0.13864957h, 0.07587672h, -0.06519269h, 0.09530391h, 0.04215073h, 0.039545458h, 0.21056756h, 0.09972659h, 0.02987125h, -0.08102741h, 0.07075036h, 0.21867757h) * max(-s3, half4(0.0h));
    result += half4x4(-0.5512795h, 0.03104814h, 0.27901977h, 0.122875504h, -0.2656715h, 0.007895486h, -0.6735937h, 0.20810314h, -0.31432617h, 0.07420857h, 0.2573659h, -0.35361463h, 0.19826569h, -0.47774056h, 0.15816487h, -0.29203883h) * max(-s4, half4(0.0h));
    result += half4x4(0.35078493h, -0.07371588h, -0.026663188h, -0.20976657h, -0.009644347h, 0.037428845h, -0.33933878h, -0.010807704h, 0.088060796h, 0.16753472h, -0.12296045h, 0.17563403h, 0.1501952h, 0.07353703h, 0.32531765h, 0.11667607h) * max(-s5, half4(0.0h));
    result += half4x4(0.096126616h, -0.058021486h, -0.03439203h, 0.06868024h, 0.047914367h, 0.026945053h, 0.04207778h, 0.046023168h, 0.16024022h, 0.07846185h, 0.004195093h, 0.07272046h, -0.10458233h, -0.0904536h, 0.16049337h, 0.015941419h) * max(-s6, half4(0.0h));
    result += half4x4(0.032256138h, -0.055398785h, 0.079738356h, 0.113359064h, 0.11975066h, -0.074372105h, 0.102006756h, -0.011490042h, 0.15155345h, 0.0025528704h, 0.23328577h, -0.059241068h, -0.067783386h, -0.18220833h, 0.0057692174h, 0.039900843h) * max(-s7, half4(0.0h));
    result += half4x4(-0.06173998h, -0.07121991h, -0.01118306h, -0.063749574h, -0.032665797h, 0.0014987896h, 0.03113169h, 0.06916617h, 0.0066490914h, -0.052818965h, -0.050131317h, 0.10337558h, -0.030870482h, -0.14671221h, 0.12152145h, -0.05003445h) * max(-s8, half4(0.0h));
    result += half4(-0.010524109h, -0.008519857h, -0.08958723h, -0.07917139h);
    outTex.write(result, gid);
}

// Anime4K-v3.2-Upscale-Denoise-CNN-x2-(M)-Conv-4x3x3x8
kernel void anime4k_denoise_m_5(
    texture2d<half, access::sample> conv_4 [[texture(0)]],
    texture2d<half, access::write> outTex [[texture(1)]],
    uint2 gid [[thread_position_in_grid]]
) {
    const float2 pos = pixelCenter(outTex, gid);
    const float2 d = 1.0f / textureSize(conv_4);
    const half4 s0 = conv_4.sample(linearClamp, pos + d * float2(-1.0f, -1.0f));
    const half4 s1 = conv_4.sample(linearClamp, pos + d * float2(-1.0f, 0.0f));
    const half4 s2 = conv_4.sample(linearClamp, pos + d * float2(-1.0f, 1.0f));
    const half4 s3 = conv_4.sample(linearClamp, pos + d * float2(0.0f, -1.0f));
    const half4 s4 = conv_4.sample(linearClamp, pos);
    const half4 s5 = conv_4.sample(linearClamp, pos + d * float2(0.0f, 1.0f));
    const half4 s6 = conv_4.sample(linearClamp, pos + d * float2(1.0f, -1.0f));
    const half4 s7 = conv_4.sample(linearClamp, pos + d * float2(1.0f, 0.0f));
    const half4 s8 = conv_4.sample(linearClamp, pos + d * float2(1.0f, 1.0f));
    half4 result = half4x4(0.11029161h, 0.027180295h, -0.115622066h, 0.16493714h, 0.29633296h, -0.11739625h, -0.36390316h, 0.15221693h, -0.009233659h, -0.062213745h, -0.07184558h, 0.07418268h, -0.05182182h, 0.0066014086h, -0.006811494h, -0.010030367h) * max(s0, half4(0.0h));
    result += half4x4(-0.18361749h, 0.08565693h, 0.24127418h, -0.20478591h, 0.6198113h, -0.17994536h, -0.011840256h, 0.120292775h, 0.2873902h, -0.019704796h, -0.062267166h, 0.0104749305h, -0.048370067h, -0.028105626h, 0.11494511h, -0.15941763h) * max(s1, half4(0.0h));
    result += half4x4(-0.08084502h, 0.10195475h, -0.03200553h, 0.032734055h, 0.030348243h, -0.028927604h, 0.045914374h, 0.029237835h, 0.07756032h, -0.06346545h, -0.290196h, 0.057043966h, 0.13982558h, -0.12195619h, -0.15895663h, -0.10097537h) * max(s2, half4(0.0h));
    result += half4x4(-0.12018707h, -0.320156h, -0.4089669h, 0.26015735h, 0.59622765h, -0.05654362h, 0.28581724h, 0.32069868h, -0.0013007161h, -0.060870633h, -0.2732852h, 0.2357145h, 0.2137239h, 0.0110256495h, -0.069258444h, 0.113870576h) * max(s3, half4(0.0h));
    result += half4x4(0.54700065h, -0.072552234h, 0.27267826h, -0.26660076h, 0.7043544h, 0.18192886h, 0.80024594h, 0.2447395h, -0.3289639h, -0.2681839h, 0.063631415h, -1.0118654h, 0.45691678h, 0.42904988h, -0.2301862h, -0.6652257h) * max(s4, half4(0.0h));
    result += half4x4(0.19215634h, 0.030154131h, 0.07679603h, 0.50318545h, 0.056434657h, 0.028623195h, -0.14471184h, -0.13905096h, -0.03254216h, -0.1191584h, -0.18907212h, 0.49208716h, 0.5069476h, -0.1490824h, -0.104480386h, -0.06595394h) * max(s5, half4(0.0h));
    result += half4x4(-0.08893682h, 0.13113782h, 0.023672188h, 0.013086517h, -0.25986442h, 0.038162243h, -0.10951209h, -0.2027832h, -0.013547809h, -0.029482972h, -0.17670235h, 0.13529542h, -0.0621569h, -0.0979757h, -0.10714689h, -0.08474307h) * max(s6, half4(0.0h));
    result += half4x4(-0.032828752h, 0.00037559783h, 0.023968933h, -0.047482926h, -0.20302027h, 0.08830911h, -0.20885307h, -0.11137413h, 0.16585048h, -0.076796696h, -0.030462325h, -0.2020944h, 0.048723634h, -0.45607433h, -0.29950324h, -0.5867916h) * max(s7, half4(0.0h));
    result += half4x4(0.008863689h, 0.061761267h, -0.039097138h, 0.24465923h, -0.05917457h, -0.21383028h, -0.085846715h, -0.14150433h, 0.0988731h, -0.0160538h, -0.045119412h, 0.095252946h, -0.057551738h, 0.21348421h, -0.03480491h, -0.26071647h) * max(s8, half4(0.0h));
    result += half4x4(-0.21351442h, 0.10038809h, 0.34001955h, -0.100911774h, 0.0208522h, -0.028755441h, 0.025793588h, 0.013080005h, 0.03849989h, 0.13662058h, 0.04311886h, 0.17398632h, -0.01397261h, -0.016415505h, -0.0070752064h, 0.007656161h) * max(-s0, half4(0.0h));
    result += half4x4(-0.280189h, 0.09252764h, -0.077729605h, 0.12662902h, -0.10433321h, 0.03644144h, -0.06625324h, 0.05696802h, 0.15468478h, 0.08328583h, 0.069849946h, 0.061947342h, -0.05560477h, -0.0074776993h, -0.15365681h, -0.03526299h) * max(-s1, half4(0.0h));
    result += half4x4(0.05886785h, 0.15303846h, 0.0066637015h, -0.19983207h, -0.07803175h, -0.10772685h, -0.12690999h, -0.08275092h, 0.033436153h, 0.08424011h, 0.17092863h, 0.0043526487h, 0.014620474h, 0.044702258h, 0.1686881h, -0.016890949h) * max(-s2, half4(0.0h));
    result += half4x4(0.1833738h, 0.14381635h, -0.025888365h, -0.14182197h, -0.25804865h, 0.07216123h, 0.025790794h, 0.14096753h, 0.023591481h, 0.15610993h, 0.026975863h, 0.008755717h, -0.13039349h, -0.063048325h, -0.121329494h, -0.12331732h) * max(-s3, half4(0.0h));
    result += half4x4(0.0005065098h, 0.44017914h, 0.18493074h, 0.13099027h, -0.36087477h, -0.37567857h, -0.48981526h, 0.5590752h, -0.23918836h, 0.19170256h, 0.16816153h, -0.29986876h, -0.44738817h, 0.018545123h, 0.66217834h, 0.31810755h) * max(-s4, half4(0.0h));
    result += half4x4(-0.16725904h, 0.05753713h, 0.058880586h, -0.336765h, 0.013667228h, 0.056172702h, 0.13465533h, -0.07573556h, -0.06313958h, 0.06746643h, 0.18878669h, 0.09404202h, -0.21780397h, 0.12862128h, -0.09476746h, -0.34096682h) * max(-s5, half4(0.0h));
    result += half4x4(-0.07169524h, 0.072302215h, 0.052789338h, -0.14035568h, 0.078670934h, -0.22246763h, -0.0098074945h, 0.024950746h, 0.10949147h, 0.06182366h, 0.021721192h, 0.12129548h, 0.094007075h, 0.06076156h, 0.016474832h, 0.08092115h) * max(-s6, half4(0.0h));
    result += half4x4(-0.10960447h, 0.1878152h, -0.029822018h, 0.10598909h, 0.1582181h, 0.086522795h, 0.093725055h, 0.12908185h, 0.23202112h, -0.28859115h, 0.26614165h, 0.124523655h, 0.19427507h, 0.059677128h, 0.003624697h, 0.44220912h) * max(-s7, half4(0.0h));
    result += half4x4(-0.03620583h, -0.102766834h, 0.025527107h, -0.11316131h, -0.1507822h, 0.0543862h, -0.08225627h, -0.06438472h, 0.04580623h, 0.6329729h, 0.23854075h, 0.35752076h, 0.04363613h, -0.12580468h, -0.0006126687h, -0.04995386h) * max(-s8, half4(0.0h));
    result += half4(0.060475674h, -0.042036578h, 0.06406282h, 0.05569301h);
    outTex.write(result, gid);
}

// Anime4K-v3.2-Upscale-Denoise-CNN-x2-(M)-Conv-4x3x3x8
kernel void anime4k_denoise_m_6(
    texture2d<half, access::sample> conv_5 [[texture(0)]],
    texture2d<half, access::write> outTex [[texture(1)]],
    uint2 gid [[thread_position_in_grid]]
) {
    const float2 pos = pixelCenter(outTex, gid);
    const float2 d = 1.0f / textureSize(conv_5);
    const half4 s0 = conv_5.sample(linearClamp, pos + d * float2(-1.0f, -1.0f));
    const half4 s1 = conv_5.sample(linearClamp, pos + d * float2(-1.0f, 0.0f));
    const half4 s2 = conv_5.sample(linearClamp, pos + d * float2(-1.0f, 1.0f));
    const half4 s3 = conv_5.sample(linearClamp, pos + d * float2(0.0f, -1.0f));
    const half4 s4 = conv_5.sample(linearClamp, pos);
    const half4 s5 = conv_5.sample(linearClamp, pos + d * float2(0.0f, 1.0f));
    const half4 s6 = conv_5.sample(linearClamp, pos + d * float2(1.0f, -1.0f));
    const half4 s7 = conv_5.sample(linearClamp, pos + d * float2(1.0f, 0.0f));
    const half4 s8 = conv_5.sample(linearClamp, pos + d * float2(1.0f, 1.0f));
    half4 result = half4x4(0.008187961h, -0.08433309h, -0.17281345h, 0.1306418h, -0.2925821h, 0.20668334h, 0.14854355h, -0.15960559h, 0.08599311h, -0.096088655h, -0.10121403h, 0.067429096h, 0.049158614h, 0.036637552h, 0.22137405h, -0.17016457h) * max(s0, half4(0.0h));
    result += half4x4(0.024813082h, 0.028489944h, 0.06814137h, -0.1245949h, 0.54239255h, 0.08648708h, 0.28979865h, 0.110916786h, -0.1927179h, -0.17756873h, -0.1878214h, 0.05795718h, -0.080397904h, 0.22125137h, 0.1907366h, -0.016493658h) * max(s1, half4(0.0h));
    result += half4x4(0.027259264h, 0.01494357h, 0.04852894h, 0.037580628h, 0.031005561h, 0.003570554h, -0.072993h, -0.053475574h, 0.031119492h, -0.14140029h, -0.10386501h, -0.015266508h, 0.01153506h, 0.16006693h, 0.088294305h, 0.04201491h) * max(s2, half4(0.0h));
    result += half4x4(0.13026185h, 0.097255h, 0.49145448h, -0.33619553h, -0.21144676h, 0.019042643h, -0.27274492h, 0.3033865h, 0.14040698h, -0.13656893h, 0.28211337h, -0.26930946h, -0.1626638h, 0.105105706h, -0.50837296h, 0.39536825h) * max(s3, half4(0.0h));
    result += half4x4(-0.42495522h, 0.14972518h, 0.0007564128h, 0.37367433h, 0.44553527h, 0.3338494h, -0.26058698h, 0.087256804h, -0.4324135h, 0.20706014h, 0.33552194h, -0.13375738h, -0.13469471h, 0.22374928h, -0.36969653h, -0.34171587h) * max(s4, half4(0.0h));
    result += half4x4(0.26543954h, -0.004381978h, 0.10609993h, -0.09718426h, -0.15620759h, -0.03287476h, 0.093032375h, 0.00028344034h, -0.11699793h, -0.016492033h, 0.023340177h, 0.0062737763h, -0.14305823h, -0.2721832h, -0.160177h, -0.06915171h) * max(s5, half4(0.0h));
    result += half4x4(0.03334679h, 0.12436332h, -0.13226178h, 0.13868971h, 0.017779246h, -0.012697869h, -0.11553709h, 0.08638636h, 0.0955215h, -0.0309646h, 0.040856246h, -0.03978358h, 0.023490254h, -0.07178907h, 0.23794931h, -0.1714287h) * max(s6, half4(0.0h));
    result += half4x4(-0.11820261h, 0.116130814h, 0.58924234h, -0.37785482h, 0.016644944h, -0.071019046h, 0.0076222476h, -0.024118654h, -0.076183304h, -0.14971451h, 0.06356606h, -0.07225465h, -0.17400762h, 0.030856986h, 0.03957665h, -0.0070553776h) * max(s7, half4(0.0h));
    result += half4x4(0.10954708h, 0.063694h, -0.058218896h, 0.0010372304h, 0.032423936h, 0.006164447h, -0.031383317h, 0.012955956h, -0.17115591h, 0.16328962h, 0.07279567h, 0.06571465h, 0.005532307h, 0.13575353h, 0.04082173h, 0.041579492h) * max(s8, half4(0.0h));
    result += half4x4(0.03146011h, -0.08227295h, -0.03498218h, 0.04772092h, 0.12055223h, -0.12383867h, 0.05448358h, -0.07948453h, -0.019064998h, -0.0964146h, -0.024651276h, 0.041473705h, -0.06493721h, -0.054806646h, -0.21607941h, 0.20078054h) * max(-s0, half4(0.0h));
    result += half4x4(-0.25740683h, -0.33160943h, -0.37422308h, 0.12679969h, -0.032204475h, 0.41485202h, 0.4538808h, -0.082535125h, 0.11784846h, 0.10195789h, 0.064491615h, -0.10170162h, -0.09500746h, -0.15640756h, -0.079364255h, -0.12576963h) * max(-s1, half4(0.0h));
    result += half4x4(-0.02532797h, -0.014487023h, -0.09441118h, -0.060885422h, -0.41196415h, -0.1359501h, 0.07101173h, -0.053279232h, 0.010979353h, 0.1914526h, 0.054606825h, 0.015926225h, 0.10410896h, 0.010272597h, -0.048138764h, -0.02698072h) * max(-s2, half4(0.0h));
    result += half4x4(-0.35856235h, 0.099759184h, -0.11972965h, -0.03850837h, -0.5143867h, 0.3721666h, -0.100802526h, 0.21814734h, -0.11864143h, 0.15086797h, 0.047075786h, -0.14188164h, 0.48882273h, -0.12767795h, 0.4937544h, -0.41288656h) * max(-s3, half4(0.0h));
    result += half4x4(0.21679138h, 0.023770422h, -0.5454043h, 0.18567741h, 0.15965948h, -0.84900963h, -0.4684333h, -0.21884751h, 0.5876668h, -0.9346244h, -0.30144307h, 0.97177315h, 0.24103107h, 0.35953388h, 0.2032729h, 1.2934744h) * max(-s4, half4(0.0h));
    result += half4x4(-0.5121466h, -0.123357795h, 0.1833694h, 0.048652876h, -0.20895603h, 0.0619325h, 0.064119816h, 0.072841786h, -0.21813762h, -0.126957h, -0.23441431h, -0.009071302h, -0.09766064h, -0.12546945h, 0.086008705h, -0.0072638122h) * max(-s5, half4(0.0h));
    result += half4x4(0.15312338h, -0.051029235h, 0.07638347h, -0.14028431h, 0.10694411h, -0.14639509h, 0.3193828h, -0.22767228h, -0.19987194h, 0.18207504h, -0.19648756h, 0.24752761h, -0.03402804h, -0.04186147h, -0.20177092h, 0.09467012h) * max(-s6, half4(0.0h));
    result += half4x4(-0.3587345h, -0.20358992h, -0.11016057h, 0.21079709h, -0.26201126h, 0.040362626h, 0.3186598h, -0.059521858h, 0.27564716h, -0.041431133h, 0.19315968h, -0.30228892h, 0.01191173h, -0.10380854h, 0.03030344h, 0.026699625h) * max(-s7, half4(0.0h));
    result += half4x4(0.13373446h, -0.011457521h, -0.24851708h, 0.06563771h, -0.051668253h, 0.09096929h, -0.013976447h, 0.041433394h, -0.046981215h, -0.00015144625h, 0.05696515h, 0.024501698h, 0.2714476h, -0.017434085h, 0.025333954h, -0.054034695h) * max(-s8, half4(0.0h));
    result += half4(0.06757453h, -0.021112159h, -0.015639946h, 0.05520713h);
    outTex.write(result, gid);
}

// Anime4K-v3.2-Upscale-Denoise-CNN-x2-(M)-Conv-4x1x1x56
kernel void anime4k_denoise_m_7(
    texture2d<half, access::sample> conv [[texture(0)]],
    texture2d<half, access::sample> conv_1 [[texture(1)]],
    texture2d<half, access::sample> conv_2 [[texture(2)]],
    texture2d<half, access::sample> conv_3 [[texture(3)]],
    texture2d<half, access::sample> conv_4 [[texture(4)]],
    texture2d<half, access::sample> conv_5 [[texture(5)]],
    texture2d<half, access::sample> conv_6 [[texture(6)]],
    texture2d<half, access::write> outTex [[texture(7)]],
    uint2 gid [[thread_position_in_grid]]
) {
    const float2 pos = pixelCenter(outTex, gid);
    const half4 s0 = conv.sample(linearClamp, pos);
    const half4 s1 = conv_1.sample(linearClamp, pos);
    const half4 s2 = conv_2.sample(linearClamp, pos);
    const half4 s3 = conv_3.sample(linearClamp, pos);
    const half4 s4 = conv_4.sample(linearClamp, pos);
    const half4 s5 = conv_5.sample(linearClamp, pos);
    const half4 s6 = conv_6.sample(linearClamp, pos);
    half4 result = half4x4(0.03795613h, 0.09572901h, 0.019826923h, 0.10568741h, -0.0030050736h, -0.018890928h, 0.0095737h, 0.00807826h, -0.022741016h, 0.0046556294h, -0.017018225h, -0.010523109h, -0.017621946h, -0.0006488902h, -0.009405731h, -0.0027796263h) * max(s0, half4(0.0h));
    result += half4x4(-0.046617493h, -0.018167915h, -0.039274286h, -0.027566826h, -0.015821747h, 0.003789104h, -0.0020801623h, 0.004032968h, -0.05708595h, -0.018440764h, -0.032891296h, 0.004184342h, 0.047413353h, 0.0034510887h, 0.019148773h, -0.0035636695h) * max(-s0, half4(0.0h));
    result += half4x4(-0.046619494h, -0.017274255h, -0.03372405h, -0.011152855h, 0.10981248h, 0.036214054h, 0.07969624h, 0.05590572h, -0.031791378h, -0.00307391h, -0.0032425344h, 0.0025762853h, 0.0053703627h, -0.02076939h, -0.00058634114h, -0.012593452h) * max(s1, half4(0.0h));
    result += half4x4(0.110471316h, 0.031102506h, 0.07860556h, -0.018570926h, -0.05038586h, -0.07667239h, -0.0819002h, -0.08958284h, 0.03846167h, -0.007570915h, 0.008598097h, -0.0082979705h, -0.03610172h, -0.022735123h, 0.02343143h, 0.030037913h) * max(-s1, half4(0.0h));
    result += half4x4(-0.075562544h, -0.020187575h, -0.020969959h, 0.0062222136h, 0.019780673h, 0.059694994h, 0.019240001h, 0.05951303h, 0.004168261h, 0.00041100322h, -0.0013793377h, 0.002048099h, -0.040564027h, -0.031818517h, -0.015498987h, -0.02695407h) * max(s2, half4(0.0h));
    result += half4x4(-0.0016428401h, 0.018965026h, -0.013192817h, -0.008289604h, -0.044686675h, -0.009061507h, -0.049217258h, -0.043777503h, -0.07308355h, -0.063734084h, 0.019393511h, -0.028853234h, 0.057311818h, 0.04126226h, 0.086301416h, 0.11784249h) * max(-s2, half4(0.0h));
    result += half4x4(-0.06087458h, 0.046508487h, -0.10723279h, 0.017619802h, 0.13637137h, 0.2054238h, 0.013641375h, 0.091581754h, 0.03556439h, 0.0500333h, 0.0696777h, 0.0922045h, -0.020914901h, -0.025425691h, -0.050319638h, -0.049094327h) * max(s3, half4(0.0h));
    result += half4x4(0.0030941095h, -0.008679898h, -0.05815756h, -0.038728733h, -0.062450465h, -0.073838525h, -0.030359933h, -0.08355475h, -0.039032117h, -0.0689333h, -0.04834296h, -0.079471886h, 0.09694701h, 0.17491414h, 0.093450785h, 0.16742545h) * max(-s3, half4(0.0h));
    result += half4x4(0.035618782h, -0.027659958h, 0.055540156h, 0.013073733h, 0.12144545h, 0.05981087h, -0.015131131h, -0.0476281h, -0.090847984h, 0.005347584h, 0.015588529h, 0.024184622h, -0.10743599h, -0.01785147h, -0.08566232h, -0.14611128h) * max(s4, half4(0.0h));
    result += half4x4(-0.03812077h, 0.018126076h, -0.016625525h, -0.06906415h, -0.06267368h, -0.058914356h, 0.0009385371h, -0.026746314h, 0.048242237h, 0.028906677h, -0.028120263h, -0.004209134h, 0.009636235h, 0.013206963h, 0.07449269h, 0.038961377h) * max(-s4, half4(0.0h));
    result += half4x4(-0.014510558h, -0.021065345h, 0.09356215h, -0.005815953h, 0.08807958h, 0.067895725h, 0.08723713h, 0.057831496h, -0.10227873h, -0.07699344h, -0.06321843h, -0.07448854h, 0.09820774h, 0.007563063h, -0.14045772h, -0.014161681h) * max(s5, half4(0.0h));
    result += half4x4(-0.18385889h, 0.2255883h, -0.29741547h, 0.14618248h, -0.08100661h, -0.06860545h, -0.112705804h, -0.122642964h, -0.06736901h, 0.06971933h, 0.12909706h, -0.0418256h, -0.32786265h, 0.032497127h, 0.4390302h, 0.032726523h) * max(-s5, half4(0.0h));
    result += half4x4(0.10560793h, 0.083280005h, -0.20369564h, -0.14290833h, -0.119196005h, -0.028741803h, 0.020456403h, -0.06509816h, 0.073811695h, 0.02724128h, -0.08691891h, 0.10240907h, 0.16827166h, -0.17502932h, -0.18295282h, 0.15154512h) * max(s6, half4(0.0h));
    result += half4x4(0.0036247042h, -0.002368346h, 0.049646147h, 0.058079436h, 0.14403848h, 0.07125248h, 0.040327612h, -0.013934329h, 0.03871744h, -0.1717596h, 0.20666012h, -0.24093682h, -0.09846371h, 0.011563227h, 0.11973811h, -0.0574434h) * max(-s6, half4(0.0h));
    result += half4(0.022095086h, 0.021079032h, 0.030224537h, 0.02154015h);
    outTex.write(result, gid);
}

// Anime4K-v3.2-Upscale-Denoise-CNN-x2-(M)-Depth-to-Space
kernel void anime4k_denoise_m_8(
    texture2d<half, access::sample> mainTex [[texture(0)]],
    texture2d<half, access::sample> conv_last [[texture(1)]],
    texture2d<half, access::write> outTex [[texture(2)]],
    uint2 gid [[thread_position_in_grid]]
) {
    const float2 pos = pixelCenter(outTex, gid);
    const float2 size = textureSize(conv_last);
    const float2 f = fract(pos * size);
    const int2 i = int2(f * 2.0f);
    const float2 at = (float2(0.5f) - f) / size + pos;
    const half c0 = conv_last.sample(linearClamp, at)[i.y * 2 + i.x];
    const half c1 = c0;
    const half c2 = c1;
    const half c3 = c2;
    outTex.write(half4(c0, c1, c2, c3) + mainTex.sample(linearClamp, pos), gid);
}

// Anime4K-v3.2-Upscale-Denoise-CNN-x2-(S)-Conv-4x3x3x3
kernel void anime4k_denoise_s_0(
    texture2d<half, access::sample> mainTex [[texture(0)]],
    texture2d<half, access::write> outTex [[texture(1)]],
    uint2 gid [[thread_position_in_grid]]
) {
    const float2 pos = pixelCenter(outTex, gid);
    const float2 d = 1.0f / textureSize(mainTex);
    const half4 s0 = mainTex.sample(linearClamp, pos + d * float2(-1.0f, -1.0f));
    const half4 s1 = mainTex.sample(linearClamp, pos + d * float2(-1.0f, 0.0f));
    const half4 s2 = mainTex.sample(linearClamp, pos + d * float2(-1.0f, 1.0f));
    const half4 s3 = mainTex.sample(linearClamp, pos + d * float2(0.0f, -1.0f));
    const half4 s4 = mainTex.sample(linearClamp, pos);
    const half4 s5 = mainTex.sample(linearClamp, pos + d * float2(0.0f, 1.0f));
    const half4 s6 = mainTex.sample(linearClamp, pos + d * float2(1.0f, -1.0f));
    const half4 s7 = mainTex.sample(linearClamp, pos + d * float2(1.0f, 0.0f));
    const half4 s8 = mainTex.sample(linearClamp, pos + d * float2(1.0f, 1.0f));
    half4 result = half4x4(6.5515305e-05h, 0.09565814h, -0.0022499533h, 0.14627136h, -0.0065872427h, 0.1441769h, 0.17772098h, 0.16298898h, 0.03727593h, 0.02010636h, 0.013131043h, 0.07891907h, 0.0h, 0.0h, 0.0h, 0.0h) * s0;
    result += half4x4(0.029612074h, -0.01204274h, 0.07698074h, 0.3855172h, 0.0045466167h, -0.0859741h, 0.26930287h, 0.67549795h, -0.036623597h, 0.051749162h, -0.04714053h, 0.16092339h, 0.0h, 0.0h, 0.0h, 0.0h) * s1;
    result += half4x4(-0.030328937h, -0.15884648h, 0.0082092965h, -0.05052196h, 0.041409027h, -0.23017453h, 0.31568366h, 0.05136558h, -0.0106390705h, -0.12503141h, -0.07030922h, -0.08512375h, 0.0h, 0.0h, 0.0h, 0.0h) * s2;
    result += half4x4(0.059616547h, -0.12322959h, 0.058520414h, -0.039292034h, 0.08059592h, -0.22441447h, 0.15380386h, -0.17675085h, -0.009270574h, 0.034731936h, -0.048767723h, 0.025933916h, 0.0h, 0.0h, 0.0h, 0.0h) * s3;
    result += half4x4(-0.4495482h, 0.37551787h, -0.4227873h, -0.4890034h, -0.9007091h, 0.7524192h, -1.271679h, -0.68366605h, -0.07302573h, 0.09378561h, 0.010367829h, -0.24593607h, 0.0h, 0.0h, 0.0h, 0.0h) * s4;
    result += half4x4(0.12684742h, -0.11042779h, 0.01793761h, 0.06982078h, 0.12901784h, -0.10123104h, -0.2129385h, -0.15062876h, 0.019824497h, -0.015181707h, 0.070795976h, 0.13549626h, 0.0h, 0.0h, 0.0h, 0.0h) * s5;
    result += half4x4(-0.036070887h, -0.2733308h, 0.05836442h, -0.06817092h, -0.08980838h, -0.514616h, 0.2965783h, 0.103823625h, -0.015213521h, -0.16376303h, 0.0017071419h, -0.0922202h, 0.0h, 0.0h, 0.0h, 0.0h) * s6;
    result += half4x4(-0.053406045h, 0.011273207h, -0.05544644h, 0.09432561h, -0.04143601h, -0.0783786h, -0.39899537h, 0.040322974h, -0.046442945h, 0.052499074h, 0.03397099h, 0.05516481h, 0.0h, 0.0h, 0.0h, 0.0h) * s7;
    result += half4x4(0.35976252h, 0.197882h, 0.031213427h, -0.02211337h, 0.7940331h, 0.327452h, 0.30120966h, 0.03181121h, 0.13782893h, 0.060073618h, -0.00940469h, -0.0358819h, 0.0h, 0.0h, 0.0h, 0.0h) * s8;
    result += half4(-0.004601904h, -0.0030944077h, 0.14569537h, -0.016794242h);
    outTex.write(result, gid);
}

// Anime4K-v3.2-Upscale-Denoise-CNN-x2-(S)-Conv-4x3x3x8
kernel void anime4k_denoise_s_1(
    texture2d<half, access::sample> conv [[texture(0)]],
    texture2d<half, access::write> outTex [[texture(1)]],
    uint2 gid [[thread_position_in_grid]]
) {
    const float2 pos = pixelCenter(outTex, gid);
    const float2 d = 1.0f / textureSize(conv);
    const half4 s0 = conv.sample(linearClamp, pos + d * float2(-1.0f, -1.0f));
    const half4 s1 = conv.sample(linearClamp, pos + d * float2(-1.0f, 0.0f));
    const half4 s2 = conv.sample(linearClamp, pos + d * float2(-1.0f, 1.0f));
    const half4 s3 = conv.sample(linearClamp, pos + d * float2(0.0f, -1.0f));
    const half4 s4 = conv.sample(linearClamp, pos);
    const half4 s5 = conv.sample(linearClamp, pos + d * float2(0.0f, 1.0f));
    const half4 s6 = conv.sample(linearClamp, pos + d * float2(1.0f, -1.0f));
    const half4 s7 = conv.sample(linearClamp, pos + d * float2(1.0f, 0.0f));
    const half4 s8 = conv.sample(linearClamp, pos + d * float2(1.0f, 1.0f));
    half4 result = half4x4(-0.103708945h, -0.050891697h, -0.2067834h, -0.033582103h, -0.08676132h, 0.15528207h, -0.10070597h, -0.13641205h, 0.030959459h, 0.12798834h, -0.058627255h, -0.008511715h, 0.023304658h, -0.027084433h, 0.120355256h, -0.023104342h) * max(s0, half4(0.0h));
    result += half4x4(0.0550643h, -0.26851672h, 0.11073926h, 0.21989855h, 0.012853378h, 0.028077757h, 0.073306665h, -0.04551125h, 0.16005373h, -0.018154016h, -0.12347146h, -0.07590073h, -0.10193998h, 0.084696375h, 0.04041413h, -0.030883553h) * max(s1, half4(0.0h));
    result += half4x4(-0.04816972h, 0.0804637h, 0.0071406h, -0.08482986h, 0.11176785h, 0.060121994h, -0.047804814h, -0.036170192h, 0.01989302h, -0.12537469h, -0.16283676h, 0.19132937h, -0.052577138h, -0.005143432h, 0.045614418h, 0.04198543h) * max(s2, half4(0.0h));
    result += half4x4(-0.33660156h, 0.036350835h, -0.4623589h, -0.04140598h, 0.2436438h, -0.044735093h, 0.20876355h, -0.004252532h, 0.81046224h, -0.18550895h, 0.32743093h, 0.109012894h, -0.34675312h, -0.03464997h, -0.09489919h, -0.07961427h) * max(s3, half4(0.0h));
    result += half4x4(-0.08862038h, -0.8168393h, 0.03584266h, 0.32159033h, 0.06634099h, 0.2985745h, -0.18204363h, -0.016070427h, 0.35503992h, 1.1388919h, 0.16171643h, -0.63834023h, -0.0037699202h, -0.27919513h, -0.20949292h, 0.03270466h) * max(s4, half4(0.0h));
    result += half4x4(0.021701936h, -0.04537874h, -0.05514495h, 0.23225744h, 0.024968185h, 0.1816845h, 0.03485249h, -0.28249854h, -0.37759346h, -0.3225813h, 0.021595621h, 0.17104608h, -0.0044055753h, 0.01621266h, -0.015169225h, 0.08956203h) * max(s5, half4(0.0h));
    result += half4x4(-0.033255238h, -0.110517226h, 0.10664505h, 0.019566126h, -0.0695305h, 0.059743922h, -0.19161415h, -0.024217626h, -0.08578889h, -0.16358584h, -0.23050265h, -0.004697784h, -0.060790297h, 0.1174991h, 0.08205285h, -0.011846926h) * max(s6, half4(0.0h));
    result += half4x4(0.6119327h, 0.0791928h, -0.118774265h, 0.42233524h, -0.16248553h, -0.017692063h, 0.13530938h, -0.3207985h, -0.147722h, -0.24525681h, 0.05243329h, -0.38583818h, 0.5147888h, -0.072632834h, -0.6014986h, 0.26713687h) * max(s7, half4(0.0h));
    result += half4x4(0.23735437h, -0.032110002h, 0.17445332h, -0.3272264h, 0.020623574h, 0.26734766h, -0.16806662h, 0.0796467h, -0.34921628h, 0.016648084h, -0.14200358h, 0.59190625h, 0.13177821h, 0.11139572h, -0.14972521h, -0.16784541h) * max(s8, half4(0.0h));
    result += half4x4(-0.047283772h, -0.003196778h, 0.44890094h, 0.14619343h, -0.17113213h, -0.068454474h, 0.07681565h, -0.04306807h, -0.0022641511h, -0.20954822h, 0.0344229h, 0.014815744h, -0.010632933h, 0.13355999h, -0.0860752h, -0.069001146h) * max(-s0, half4(0.0h));
    result += half4x4(0.11664345h, 0.099102855h, 0.1642523h, 0.047408774h, 0.038490184h, 0.16064398h, -0.08694127h, -0.2149453h, -0.1413128h, -0.06531084h, -0.10105762h, 0.19743964h, 0.10458527h, -0.04133969h, 0.1425028h, -0.013283083h) * max(-s1, half4(0.0h));
    result += half4x4(0.0138432095h, -0.20053013h, 0.079355195h, 0.273772h, 0.05484276h, 0.13891658h, 0.16240036h, -0.25245088h, 0.011192391h, 0.104164094h, 0.08112111h, -0.250435h, -0.0559613h, -0.031029798h, -0.015725998h, 0.09240792h) * max(-s2, half4(0.0h));
    result += half4x4(0.18754779h, -0.33171803h, 0.34917468h, 0.29074225h, -0.37954012h, 0.20898043h, -0.24973525h, -0.13707505h, -0.31585664h, 0.13607393h, -0.29118514h, 0.015055187h, 0.18549949h, -0.06351915h, 0.2823401h, -0.00019733967h) * max(-s3, half4(0.0h));
    result += half4x4(0.10060476h, 0.2883022h, -0.15810104h, -0.041112892h, 0.31050095h, 0.18517002h, 0.020033397h, -0.35919502h, -0.17903808h, -0.43506318h, -0.14783014h, 0.20092726h, -0.002020754h, 0.13320895h, 0.040995706h, 0.052643474h) * max(-s4, half4(0.0h));
    result += half4x4(-0.014892139h, 0.005828587h, 0.044784732h, -0.27272886h, 0.21069369h, 0.044396695h, -0.03411123h, 0.031441864h, 0.17224072h, 0.1708587h, -0.00729118h, -0.13070418h, -0.19128975h, -0.09342688h, -0.051133234h, -0.089075714h) * max(-s5, half4(0.0h));
    result += half4x4(0.08799108h, 0.04157696h, -0.15010124h, 0.26832178h, -0.0040120087h, 0.040308744h, 0.17632529h, -0.09464763h, 0.07786305h, 0.038288828h, 0.40799135h, 0.037377868h, -0.049877923h, -0.25080636h, 0.00068664295h, 0.0013101585h) * max(-s6, half4(0.0h));
    result += half4x4(0.0353459h, -0.21445732h, 0.112647906h, -0.3513759h, 0.16887255h, 0.3224789h, -0.17073384h, 0.10875396h, 0.18919177h, 0.14288992h, 0.07364533h, 0.20205943h, -0.34363645h, -0.3520186h, 0.6763608h, -0.19051236h) * max(-s7, half4(0.0h));
    result += half4x4(-0.032245517h, 0.039594565h, -0.11825768h, 0.16509856h, 0.11749939h, -0.005166539h, 0.10740687h, -0.3794017h, 0.12722437h, 0.14066173h, 0.08025407h, -0.34773758h, -0.027300838h, -0.08963159h, 0.29774833h, 0.053532287h) * max(-s8, half4(0.0h));
    result += half4(0.022899346h, 0.033619333h, 0.030674957h, -0.017047008h);
    outTex.write(result, gid);
}

// Anime4K-v3.2-Upscale-Denoise-CNN-x2-(S)-Conv-4x3x3x8
kernel void anime4k_denoise_s_2(
    texture2d<half, access::sample> conv_1 [[texture(0)]],
    texture2d<half, access::write> outTex [[texture(1)]],
    uint2 gid [[thread_position_in_grid]]
) {
    const float2 pos = pixelCenter(outTex, gid);
    const float2 d = 1.0f / textureSize(conv_1);
    const half4 s0 = conv_1.sample(linearClamp, pos + d * float2(-1.0f, -1.0f));
    const half4 s1 = conv_1.sample(linearClamp, pos + d * float2(-1.0f, 0.0f));
    const half4 s2 = conv_1.sample(linearClamp, pos + d * float2(-1.0f, 1.0f));
    const half4 s3 = conv_1.sample(linearClamp, pos + d * float2(0.0f, -1.0f));
    const half4 s4 = conv_1.sample(linearClamp, pos);
    const half4 s5 = conv_1.sample(linearClamp, pos + d * float2(0.0f, 1.0f));
    const half4 s6 = conv_1.sample(linearClamp, pos + d * float2(1.0f, -1.0f));
    const half4 s7 = conv_1.sample(linearClamp, pos + d * float2(1.0f, 0.0f));
    const half4 s8 = conv_1.sample(linearClamp, pos + d * float2(1.0f, 1.0f));
    half4 result = half4x4(-0.0714004h, -0.0545495h, -0.050848898h, 0.04724593h, 0.2214181h, 0.26353878h, 0.07314053h, -0.18771721h, 0.06282607h, -0.03720548h, 0.020577375h, -0.08951135h, 0.40820515h, 0.012179098h, 0.52947706h, -0.48448065h) * max(s0, half4(0.0h));
    result += half4x4(0.10311368h, -0.10970221h, 0.07008208h, -0.07143153h, 0.073753305h, 0.03786335h, -0.4312538h, -0.17680745h, -0.15527713h, -0.06711554h, -0.21828765h, 0.27252844h, -0.0025433605h, 0.31595528h, -0.06065309h, 0.059542265h) * max(s1, half4(0.0h));
    result += half4x4(-0.036736265h, 0.08704119h, -0.06530063h, 0.04546563h, 0.010335546h, -0.040761005h, -0.021500558h, 0.104531065h, 0.094652064h, -0.05088704h, 0.14768088h, -0.08585825h, 0.057680476h, 0.09885713h, 0.18074304h, -0.14277679h) * max(s2, half4(0.0h));
    result += half4x4(-0.04810641h, -0.01735864h, -0.06405213h, 0.04889552h, -0.011552542h, -0.04617259h, 0.023976233h, 0.27587202h, -0.117965676h, -0.07052052h, -0.030583147h, -0.036600694h, -0.08542387h, -0.053850796h, 0.27242282h, -0.73792183h) * max(s3, half4(0.0h));
    result += half4x4(-0.1340838h, 0.1256252h, -0.040528856h, 0.13554344h, -0.13733707h, -0.14641404h, 0.42666963h, -0.4933124h, -0.34908h, 0.054332364h, -0.2768947h, 0.44689894h, 0.42182985h, -0.027279109h, -0.17136064h, -0.009496184h) * max(s4, half4(0.0h));
    result += half4x4(0.075086355h, -0.025501372h, 0.02172236h, -0.052761186h, -0.055753034h, -0.028023237h, -0.08829973h, 0.14333946h, 0.062496934h, 0.034493748h, 0.17640088h, -0.084869936h, 0.21283653h, 0.1184779h, 0.0016387368h, -0.14988145h) * max(s5, half4(0.0h));
    result += half4x4(0.054841094h, 0.040639404h, -0.025044259h, -0.071105786h, -0.07473824h, -0.04719771h, 0.016553668h, -0.10028357h, 0.009365985h, -0.0133521445h, 0.022320358h, -0.09318326h, 0.17342545h, 0.19281831h, 0.16737404h, -0.09583887h) * max(s6, half4(0.0h));
    result += half4x4(-0.03950585h, 0.091417804h, -0.021395942h, 0.08735149h, -0.029363452h, -0.04763804h, -0.1430701h, 0.15344201h, -0.006604305h, 0.05897304h, -0.13595524h, 0.083323576h, 0.008187976h, 0.12946083h, 0.14983748h, -0.08178542h) * max(s7, half4(0.0h));
    result += half4x4(-0.00046765045h, -0.07914878h, 0.03529457h, -0.007752294h, -0.10084779h, -0.1531338h, -0.1408283h, 0.20638838h, 0.01466853h, -0.059309185h, -0.11161097h, 0.08481583h, 0.090416916h, 0.081118226h, 0.08677104h, -0.20095336h) * max(s8, half4(0.0h));
    result += half4x4(0.3200496h, -0.049090706h, 0.11554867h, -0.11949655h, -0.18064958h, 0.0012254696h, -0.032284267h, 0.00076361356h, -0.13239916h, -0.13838826h, -0.20345089h, 0.00692921h, -0.2271236h, -0.07132879h, -0.097703665h, 0.29881954h) * max(-s0, half4(0.0h));
    result += half4x4(0.4095371h, 0.3008338h, -0.43109173h, -0.495734h, 0.15016843h, -0.3890023h, 1.0669806h, -0.20876339h, -0.32241493h, -0.10387533h, -0.018227777h, 0.1349976h, -0.0019588785h, -0.19263229h, 0.38952798h, 0.08135965h) * max(-s1, half4(0.0h));
    result += half4x4(0.01517036h, -0.51562387h, -0.13939962h, -0.23287989h, 0.09597558h, 0.017624658h, 0.16989397h, -0.09395267h, -0.29612765h, 0.11843327h, -0.07493133h, 0.14523852h, 0.040488124h, 0.016568637h, 0.10204776h, -0.13137013h) * max(-s2, half4(0.0h));
    result += half4x4(-0.1512155h, -0.12732185h, 0.08002965h, 0.024762904h, 0.05106389h, 0.011125884h, -0.043196492h, -0.17617282h, 0.09791206h, 0.120643355h, 0.075500526h, 0.10948051h, 0.04969893h, -0.20776172h, -0.06905779h, -0.20245977h) * max(-s3, half4(0.0h));
    result += half4x4(-0.41836104h, -0.82896453h, -0.20962712h, 0.7804863h, 0.17322528h, 0.53994787h, -0.18730208h, -0.021233026h, 0.7417944h, -0.4544313h, 0.23165174h, -0.63969344h, 0.09383021h, -0.046137553h, -0.07796646h, 0.11413524h) * max(-s4, half4(0.0h));
    result += half4x4(-0.32532063h, 0.09456587h, 0.43708017h, -0.40595353h, 0.061229162h, 0.006663704h, -0.19821976h, 0.07661682h, -0.21427135h, 0.17748164h, -0.31958643h, 0.3883502h, 0.068938896h, 0.022886515h, 0.022923468h, -0.04269318h) * max(-s5, half4(0.0h));
    result += half4x4(0.23775512h, 0.04026384h, 0.12276414h, -0.2545085h, 0.0894177h, 0.115443565h, 0.029124375h, 0.08887401h, -0.0057824687h, 0.017655179h, -0.025270017h, -0.06643964h, 0.01316084h, 0.024039604h, 0.034566984h, -0.12682836h) * max(-s6, half4(0.0h));
    result += half4x4(0.036596492h, 0.22772355h, -0.05508538h, -0.18005793h, -0.06432669h, -0.037058707h, 0.2718052h, -0.10313161h, 0.016055575h, 0.051271006h, -0.038919963h, -0.036601298h, -0.019457681h, 0.03805731h, 0.03252896h, -0.07179724h) * max(-s7, half4(0.0h));
    result += half4x4(0.15046261h, 0.13090402h, -0.023847125h, -0.039356075h, 0.045424663h, -0.20594294h, 0.2154043h, -0.18429665h, -0.07969159h, 0.08719893h, -0.057626463h, 0.08344988h, -0.018651528h, 0.047302175h, 0.060727824h, -0.035960387h) * max(-s8, half4(0.0h));
    result += half4(0.04921464h, -0.0011432811h, 0.062071066h, -0.06594219h);
    outTex.write(result, gid);
}

// Anime4K-v3.2-Upscale-Denoise-CNN-x2-(S)-Conv-4x3x3x8
kernel void anime4k_denoise_s_3(
    texture2d<half, access::sample> conv_2 [[texture(0)]],
    texture2d<half, access::write> outTex [[texture(1)]],
    uint2 gid [[thread_position_in_grid]]
) {
    const float2 pos = pixelCenter(outTex, gid);
    const float2 d = 1.0f / textureSize(conv_2);
    const half4 s0 = conv_2.sample(linearClamp, pos + d * float2(-1.0f, -1.0f));
    const half4 s1 = conv_2.sample(linearClamp, pos + d * float2(-1.0f, 0.0f));
    const half4 s2 = conv_2.sample(linearClamp, pos + d * float2(-1.0f, 1.0f));
    const half4 s3 = conv_2.sample(linearClamp, pos + d * float2(0.0f, -1.0f));
    const half4 s4 = conv_2.sample(linearClamp, pos);
    const half4 s5 = conv_2.sample(linearClamp, pos + d * float2(0.0f, 1.0f));
    const half4 s6 = conv_2.sample(linearClamp, pos + d * float2(1.0f, -1.0f));
    const half4 s7 = conv_2.sample(linearClamp, pos + d * float2(1.0f, 0.0f));
    const half4 s8 = conv_2.sample(linearClamp, pos + d * float2(1.0f, 1.0f));
    half4 result = half4x4(-0.04508749h, 0.00222134h, 0.013338363h, -0.0067310617h, 0.099346675h, 0.05804196h, 0.018694466h, -0.008126048h, 0.007771997h, -0.0072556734h, -0.008293339h, 0.001518462h, -0.06296499h, -0.064195156h, 0.0727399h, 0.044078834h) * max(s0, half4(0.0h));
    result += half4x4(0.20800652h, -0.016071903h, -0.08095607h, -0.03472411h, -0.20690396h, 0.061331827h, -0.10627648h, 0.12838624h, 0.036534917h, -0.006113497h, 0.029266752h, -0.002263159h, 0.2937966h, -0.05544609h, 0.14546311h, -0.01290958h) * max(s1, half4(0.0h));
    result += half4x4(0.07792222h, -7.288649e-05h, 0.2800036h, 0.019709835h, -0.010950291h, 0.021879988h, 0.037608813h, 0.055267945h, 0.018646395h, -0.016691998h, 0.03787624h, -0.006547077h, 0.03214097h, -0.018541625h, 0.12142825h, -0.070806496h) * max(s2, half4(0.0h));
    result += half4x4(-0.009798109h, -0.06606263h, 0.0010101331h, 0.009924258h, -0.10272075h, -0.07983353h, 0.028398676h, 0.04967719h, 0.12467993h, 0.06775066h, 0.017111637h, 0.012814711h, 0.0031143876h, -0.0902014h, 0.11242646h, 0.076476306h) * max(s3, half4(0.0h));
    result += half4x4(0.07650971h, 0.35096344h, 0.0612814h, 0.06036218h, 0.253547h, -0.0460987h, -0.11145313h, -0.48844674h, -0.050644107h, 0.038706005h, 0.19390784h, 0.035322774h, -0.010191005h, 0.58071h, -0.2856661h, -0.009533105h) * max(s4, half4(0.0h));
    result += half4x4(-0.071486905h, -0.036179904h, -0.07303894h, 0.19301178h, -0.11499898h, -0.024847068h, -0.0027055284h, 0.20373714h, -0.09671404h, -0.020897992h, -0.25572056h, -0.008931707h, -0.13582602h, -0.006546881h, -0.16154496h, 0.26454738h) * max(s5, half4(0.0h));
    result += half4x4(0.005463064h, 0.006769753h, 0.0039625713h, 0.014121269h, -0.068200685h, -0.057850275h, 0.008622973h, 0.061149873h, 0.017436448h, 0.11660872h, -0.02994459h, 0.008590145h, -0.03223439h, 0.052557915h, -0.011846354h, 0.03523357h) * max(s6, half4(0.0h));
    result += half4x4(-0.00015264735h, 0.0012872831h, 0.021878848h, 0.022240406h, 0.01822283h, -0.008284247h, -0.018443186h, -0.04997753h, -0.111760505h, -0.20911667h, 0.006166832h, 0.14597091h, 0.02305932h, -0.16312876h, 0.023375351h, -0.028755601h) * max(s7, half4(0.0h));
    result += half4x4(0.013701143h, 0.010794129h, 0.0024321147h, -0.018976321h, 0.0365032h, -0.006783485h, 0.01046472h, -0.08473902h, 0.057523903h, 0.029831914h, 0.0040916028h, -0.2046352h, 0.03542h, -0.034598h, 0.0031058635h, -0.20746285h) * max(s8, half4(0.0h));
    result += half4x4(0.09283864h, -0.0035849356h, 0.013190911h, -0.035437535h, 0.035798516h, 0.022954805h, -0.0029692063h, -0.006633743h, -0.13456796h, -0.011448714h, 0.011536131h, 0.046695728h, -0.0359048h, -0.01144856h, -0.0027279712h, 0.0065755467h) * max(-s0, half4(0.0h));
    result += half4x4(-0.14295974h, -0.0034393691h, 0.0051469817h, -0.021334402h, -0.05882422h, -0.003004241h, 0.011182507h, 0.0015169785h, 0.08474255h, 0.1255887h, -0.23984577h, 0.07119401h, -0.12547183h, 0.038449038h, 0.007738907h, 0.031506266h) * max(-s1, half4(0.0h));
    result += half4x4(-0.028237654h, 0.010254326h, -0.11843009h, 0.03034298h, -0.038323015h, 0.0026470951h, -0.060652684h, 0.0022312272h, -0.022539174h, -0.01008126h, 0.14868541h, 0.02881852h, -0.05327277h, -0.012296453h, -0.21280704h, -0.021286633h) * max(-s2, half4(0.0h));
    result += half4x4(-0.034825645h, 0.0877418h, -0.009103147h, 0.041650586h, 0.0135769h, -0.005229229h, 0.00082947424h, -0.0020421906h, 0.12402267h, 0.007698874h, -0.056337915h, -0.006580138h, -0.018867968h, -0.08487179h, -0.020938644h, -0.029210499h) * max(-s3, half4(0.0h));
    result += half4x4(-0.37082648h, -0.30321857h, -0.22912364h, -0.07368761h, 0.15169628h, 0.0013253551h, 0.09232649h, 0.011408914h, 0.06347244h, -0.377988h, 0.13980117h, -0.41065913h, -0.00040237256h, -0.23220152h, -0.03643865h, -0.10101427h) * max(-s4, half4(0.0h));
    result += half4x4(0.10692653h, 0.049867555h, -0.011915118h, -0.10688069h, 0.042109665h, -0.017163716h, 0.10852331h, -0.0088934945h, 0.06780516h, -0.017808875h, 0.26564032h, 0.0523693h, 0.099033475h, 0.042864073h, 0.18299587h, -0.13503626h) * max(-s5, half4(0.0h));
    result += half4x4(0.07014404h, 0.08841395h, 0.01895322h, 0.0036451078h, -0.00933168h, 0.044764042h, -0.0034986525h, 0.010701783h, -0.043601245h, -0.1375109h, 0.0039965697h, -0.054331h, 0.018830067h, 0.040386382h, 0.007759782h, -0.012478715h) * max(-s6, half4(0.0h));
    result += half4x4(0.024152381h, -0.11462646h, 0.07005155h, 0.0424638h, -0.0048070764h, 0.06089261h, -0.036675487h, 0.057459857h, 0.02478629h, 0.2926517h, -0.08248396h, -0.053960845h, 0.013205341h, 0.09851673h, -0.04310949h, -0.001428641h) * max(-s7, half4(0.0h));
    result += half4x4(0.016168298h, 0.009701502h, 0.0064305146h, -0.068672284h, -0.044653386h, -0.016051823h, -0.015055443h, 0.032019246h, -0.0829852h, -0.011304939h, 0.0023902296h, 0.30322486h, -0.023831543h, -0.0046928846h, 0.026961725h, 0.16314326h) * max(-s8, half4(0.0h));
    result += half4(-0.0031417734h, -0.002754766h, -0.004053268h, -0.003937834h);
    outTex.write(result, gid);
}

// Anime4K-v3.2-Upscale-Denoise-CNN-x2-(S)-Depth-to-Space
kernel void anime4k_denoise_s_4(
    texture2d<half, access::sample> mainTex [[texture(0)]],
    texture2d<half, access::sample> conv_last [[texture(1)]],
    texture2d<half, access::write> outTex [[texture(2)]],
    uint2 gid [[thread_position_in_grid]]
) {
    const float2 pos = pixelCenter(outTex, gid);
    const float2 size = textureSize(conv_last);
    const float2 f = fract(pos * size);
    const int2 i = int2(f * 2.0f);
    const float2 at = (float2(0.5f) - f) / size + pos;
    const half c0 = conv_last.sample(linearClamp, at)[i.y * 2 + i.x];
    const half c1 = c0;
    const half c2 = c1;
    const half c3 = c2;
    outTex.write(half4(c0, c1, c2, c3) + mainTex.sample(linearClamp, pos), gid);
}
