// Light around the film: the black bars take on the colours at the edge of the
// picture and fade out towards the end of the window.
//
// The app sets keepaspect=no, so mpv scales the picture over the whole window
// and this stage has a pixel for every pixel of the window. The last pass puts
// the picture back into its own shape and lights what is left. Everything
// hooks OUTPUT, after scaling and colour, so upscalers before it still see the
// film as it is.
//
// @ASPECT@ is replaced by the picture's shape (lib/services/ambient_lighting_service.dart).
// Every look names its level of detail: Direct3D refuses to work it out inside a loop.

//!HOOK OUTPUT
//!BIND HOOKED
//!SAVE GLOW_EIGHTH
//!WIDTH HOOKED.w 8 /
//!HEIGHT HOOKED.h 8 /
//!DESC Film glow: glow_eighth
#define LOOK(at) (HOOKED_mul * textureLod(HOOKED_raw, at, 0.0)).rgb
vec4 hook() {
    vec3 sum = vec3(0.0);
    for (int y = 0; y < 4; y++)
        for (int x = 0; x < 4; x++)
            sum += LOOK(HOOKED_pos + (vec2(float(x), float(y)) - 1.5) * 0.25 / (HOOKED_size / 8.0));
    return vec4(sum / 16.0, 1.0);
}

//!HOOK OUTPUT
//!BIND GLOW_EIGHTH
//!SAVE GLOW_FIELDS
//!WIDTH 64
//!HEIGHT 36
//!DESC Film glow: glow_fields
#define LOOK(at) (GLOW_EIGHTH_mul * textureLod(GLOW_EIGHTH_raw, at, 0.0)).rgb
vec4 hook() {
    vec3 sum = vec3(0.0);
    for (int y = 0; y < 4; y++)
        for (int x = 0; x < 4; x++)
            sum += LOOK(GLOW_EIGHTH_pos + (vec2(float(x), float(y)) - 1.5) * 0.25 / vec2(64.0, 36.0));
    return vec4(sum / 16.0, 1.0);
}

//!HOOK OUTPUT
//!BIND GLOW_FIELDS
//!SAVE GLOW_ACROSS
//!WIDTH 64
//!HEIGHT 36
//!DESC Film glow: glow_across
#define LOOK(at) (GLOW_FIELDS_mul * textureLod(GLOW_FIELDS_raw, at, 0.0)).rgb
vec4 hook() {
    vec3 sum = vec3(0.0);
    float shares = 0.0;
    for (int i = -6; i <= 6; i++) {
        float share = exp(-float(i * i) / 13.52);
        vec2 at = GLOW_FIELDS_pos + vec2(1.0, 0.0) * float(i) * GLOW_FIELDS_pt;
        sum += LOOK(1.0 - abs(1.0 - abs(at))) * share;
        shares += share;
    }
    return vec4(sum / shares, 1.0);
}

//!HOOK OUTPUT
//!BIND GLOW_ACROSS
//!SAVE GLOW_NEAR
//!WIDTH 64
//!HEIGHT 36
//!DESC Film glow: glow_near
#define LOOK(at) (GLOW_ACROSS_mul * textureLod(GLOW_ACROSS_raw, at, 0.0)).rgb
vec4 hook() {
    vec3 sum = vec3(0.0);
    float shares = 0.0;
    for (int i = -6; i <= 6; i++) {
        float share = exp(-float(i * i) / 13.52);
        vec2 at = GLOW_ACROSS_pos + vec2(0.0, 1.0) * float(i) * GLOW_ACROSS_pt;
        sum += LOOK(1.0 - abs(1.0 - abs(at))) * share;
        shares += share;
    }
    return vec4(sum / shares, 1.0);
}

//!HOOK OUTPUT
//!BIND GLOW_NEAR
//!SAVE GLOW_WIDE_FIELDS
//!WIDTH 16
//!HEIGHT 9
//!DESC Film glow: glow_wide_fields
#define LOOK(at) (GLOW_NEAR_mul * textureLod(GLOW_NEAR_raw, at, 0.0)).rgb
vec4 hook() {
    vec3 sum = vec3(0.0);
    for (int y = 0; y < 4; y++)
        for (int x = 0; x < 4; x++)
            sum += LOOK(GLOW_NEAR_pos + (vec2(float(x), float(y)) - 1.5) * 0.25 / vec2(16.0, 9.0));
    return vec4(sum / 16.0, 1.0);
}

//!HOOK OUTPUT
//!BIND GLOW_WIDE_FIELDS
//!SAVE GLOW_WIDE_ACROSS
//!WIDTH 16
//!HEIGHT 9
//!DESC Film glow: glow_wide_across
#define LOOK(at) (GLOW_WIDE_FIELDS_mul * textureLod(GLOW_WIDE_FIELDS_raw, at, 0.0)).rgb
vec4 hook() {
    vec3 sum = vec3(0.0);
    float shares = 0.0;
    for (int i = -5; i <= 5; i++) {
        float share = exp(-float(i * i) / 6.48);
        vec2 at = GLOW_WIDE_FIELDS_pos + vec2(1.0, 0.0) * float(i) * GLOW_WIDE_FIELDS_pt;
        sum += LOOK(1.0 - abs(1.0 - abs(at))) * share;
        shares += share;
    }
    return vec4(sum / shares, 1.0);
}

//!HOOK OUTPUT
//!BIND GLOW_WIDE_ACROSS
//!SAVE GLOW_WIDE
//!WIDTH 16
//!HEIGHT 9
//!DESC Film glow: glow_wide
#define LOOK(at) (GLOW_WIDE_ACROSS_mul * textureLod(GLOW_WIDE_ACROSS_raw, at, 0.0)).rgb
vec4 hook() {
    vec3 sum = vec3(0.0);
    float shares = 0.0;
    for (int i = -5; i <= 5; i++) {
        float share = exp(-float(i * i) / 6.48);
        vec2 at = GLOW_WIDE_ACROSS_pos + vec2(0.0, 1.0) * float(i) * GLOW_WIDE_ACROSS_pt;
        sum += LOOK(1.0 - abs(1.0 - abs(at))) * share;
        shares += share;
    }
    return vec4(sum / shares, 1.0);
}

//!HOOK OUTPUT
//!BIND HOOKED
//!BIND GLOW_NEAR
//!BIND GLOW_WIDE
//!DESC Film glow: picture and light
#define ASPECT @ASPECT@
#define STRENGTH 0.95
#define LOOK(picture, gain, at) (gain * textureLod(picture, at, 0.0))

// Catmull-Rom, for taking the stretch out of the picture again.
float share_of(float x) {
    x = abs(x);
    if (x < 1.0) return (1.5 * x - 2.5) * x * x + 1.0;
    if (x < 2.0) return ((-0.5 * x + 2.5) * x - 4.0) * x + 2.0;
    return 0.0;
}

// A look into a tiny picture without its grid showing (cubic B-spline). The
// four places and their shares are worked out by the caller.
#define BLENDED(picture, gain) ( \
    (LOOK(picture, gain, first) * low.x + LOOK(picture, gain, vec2(second.x, first.y)) * high.x) * low.y + \
    (LOOK(picture, gain, vec2(first.x, second.y)) * low.x + LOOK(picture, gain, second) * high.x) * high.y).rgb

void places(vec2 at, vec2 size, out vec2 first, out vec2 second, out vec2 low, out vec2 high) {
    vec2 grid = at * size - 0.5;
    vec2 f = fract(grid);
    grid -= f;
    vec2 o = 1.0 - f;
    vec2 w1 = (4.0 + f * f * (3.0 * f - 6.0)) / 6.0;
    vec2 w3 = f * f * f / 6.0;
    low = o * o * o / 6.0 + w1;
    high = 1.0 - low;
    first = (grid - 0.5 + w1 / low) / size;
    second = (grid + 1.5 + w3 / high) / size;
}

vec4 hook() {
    vec2 window = HOOKED_size;
    vec2 pixel = floor(HOOKED_pos * window);
    // Bars above and below, or at the sides. What follows only looks across them.
    bool above = ASPECT * window.y > window.x;
    vec2 along = above ? vec2(1.0, 0.0) : vec2(0.0, 1.0);
    vec2 across = 1.0 - along;
    float whole = dot(window, across);
    // Rounded the way mpv does it, so the picture stays on the same pixels.
    float film = min(whole, floor((above ? window.x / ASPECT : window.y * ASPECT) + 0.001));
    float bar = floor((whole - film) / 2.0);
    float at = dot(pixel, across) - bar;

    if (at >= 0.0 && at < film) {
        float squeeze = whole / film;
        if (squeeze < 1.0001) return LOOK(HOOKED_raw, HOOKED_mul, HOOKED_pos);
        float middle = (at + 0.5) * squeeze - 0.5;
        float start = ceil(middle - 2.0 * squeeze);
        int lines = int(min(ceil(4.0 * squeeze), 24.0));
        vec4 sum = vec4(0.0);
        float shares = 0.0;
        for (int i = 0; i < lines; i++) {
            float line = start + float(i);
            float share = share_of((line - middle) / squeeze);
            vec2 place = pixel * along + clamp(line, 0.0, whole - 1.0) * across + 0.5;
            sum += LOOK(HOOKED_raw, HOOKED_mul, place * HOOKED_pt) * share;
            shares += share;
        }
        return sum / shares;
    }

    // Sharpest and strongest at the edge of the picture, wider and weaker
    // further out, as light on a wall.
    float away = at < 0.0 ? -at - 0.5 : at - film + 0.5;
    float reach = min(bar * 1.12, 0.6 * min(film, dot(window, along)));
    float out_ = clamp(away / reach, 0.0, 1.0);
    float inward = 0.02 + 0.22 * out_;
    vec2 source = HOOKED_pos * along + (at < 0.0 ? inward : 1.0 - inward) * across;
    vec2 first, second, low, high;
    places(source, vec2(64.0, 36.0), first, second, low, high);
    vec3 near_ = BLENDED(GLOW_NEAR_raw, GLOW_NEAR_mul);
    places(source, vec2(16.0, 9.0), first, second, low, high);
    vec3 light = mix(near_, BLENDED(GLOW_WIDE_raw, GLOW_WIDE_mul), smoothstep(0.0, 0.8, out_));
    // What is bright is held back, or a white wall would fog the room.
    float grey = dot(light, vec3(0.3, 0.59, 0.11));
    light = max(vec3(0.0), grey + (light - grey) * 1.3) * STRENGTH / (1.0 + 1.1 * grey);
    return vec4(light * pow(1.0 - out_, 1.25), 1.0);
}
