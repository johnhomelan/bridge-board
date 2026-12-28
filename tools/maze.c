// Finds a way for one connection on a 0.05 mm grid over several layers; called by finish_full.py.
// Shapes: axis-aligned boxes with rounded edges (x0,y0,x1,y1,radius) or capsules (two ends, radius), each with a layer mask.
#include <math.h>
#include <stdint.h>
#include <stdlib.h>
#include <string.h>
typedef struct { double x0, y0, x1, y1, r; int mask, kind, net; } shape;       // kind 0 box, 1 capsule; net 0: other, 1: start, 2: goal, 3: a hole of any net, 4: other, but it may be cut for a price
static double dist(const shape *s, double x, double y) {
    if (!s->kind) { double dx = fmax(fmax(s->x0 - x, x - s->x1), 0), dy = fmax(fmax(s->y0 - y, y - s->y1), 0); if (dx <= 0 && dy <= 0) return fmax(fmax(s->x0 - x, x - s->x1), fmax(s->y0 - y, y - s->y1)) - s->r; return hypot(dx, dy) - s->r; }
    double ux = s->x1 - s->x0, uy = s->y1 - s->y0, l = ux * ux + uy * uy, t = l > 0 ? ((x - s->x0) * ux + (y - s->y0) * uy) / l : 0; t = t < 0 ? 0 : t > 1 ? 1 : t;
    return hypot(x - s->x0 - t * ux, y - s->y0 - t * uy) - s->r;
}
typedef struct { float f; uint32_t n; } he;
static he *H; static size_t hn, hm;
static void push(float f, uint32_t n) { if (hn == hm) H = realloc(H, (hm = hm ? hm * 2 : 1 << 16) * sizeof *H); size_t i = hn++; while (i && H[(i - 1) / 2].f > f) { H[i] = H[(i - 1) / 2]; i = (i - 1) / 2; } H[i] = (he){f, n}; }
static he pop(void) { he r = H[0], e = H[--hn]; size_t i = 0, c; while ((c = 2 * i + 1) < hn) { if (c + 1 < hn && H[c + 1].f < H[c].f) c++; if (H[c].f >= e.f) break; H[i] = H[c]; i = c; } H[i] = e; return r; }
// bits of a cell: 1 no track, 2 no via, 4 start, 8 goal, 16 a via here reaches the supply layer. soft[]: cost of going over a track that could be moved
int maze(int ns, const shape *S, int nl, const int *lay, double x0, double y0, int W, int Ht, double g, double w, double vd, double clr, double hole, const uint8_t *plane, const uint8_t *novia, double viacost, double price, int maxout, double *out) {
    size_t N = (size_t)W * Ht * nl; uint8_t *c = calloc(N, 1); float *d = malloc(N * sizeof(float)); int32_t *from = malloc(N * sizeof(int32_t)); hn = 0;
    for (size_t i = 0; i < N; i++) { d[i] = 1e9f; from[i] = -1; }
    for (int k = 0; k < ns; k++) {
        const shape *s = S + k; double R = s->r + clr + fmax(vd, w) / 2 + .3; int a = (fmin(s->x0, s->x1) - R - x0) / g, b = (fmax(s->x0, s->x1) + R - x0) / g + 1, e = (fmin(s->y0, s->y1) - R - y0) / g, f = (fmax(s->y0, s->y1) + R - y0) / g + 1;
        a = a < 0 ? 0 : a; e = e < 0 ? 0 : e; b = b >= W ? W - 1 : b; f = f >= Ht ? Ht - 1 : f;
        for (int y = e; y <= f; y++) for (int x = a; x <= b; x++) {
            double q = dist(s, x0 + x * g, y0 + y * g); size_t p = (size_t)y * W + x;
            if (s->net == 3) { if (q < hole) for (int l = 0; l < nl; l++) c[p + (size_t)l * W * Ht] |= 2; continue; }
            if (s->net == 0) { if (q < clr + vd / 2) for (int l = 0; l < nl; l++) c[p + (size_t)l * W * Ht] |= 2; if (q < clr + w / 2) for (int l = 0; l < nl; l++) if (s->mask >> lay[l] & 1) c[p + (size_t)l * W * Ht] |= 1; }
            else if (s->net == 4) { if (q < clr + vd / 2) for (int l = 0; l < nl; l++) c[p + (size_t)l * W * Ht] |= 64; if (q < clr + w / 2) for (int l = 0; l < nl; l++) if (s->mask >> lay[l] & 1) c[p + (size_t)l * W * Ht] |= 32; }
            else if (q < -.03) for (int l = 0; l < nl; l++) if (s->mask >> lay[l] & 1) c[p + (size_t)l * W * Ht] |= s->net == 1 ? 4 : 8;
        }
    }
    for (size_t p = 0; p < (size_t)W * Ht; p++) for (int l = 0; l < nl; l++) { if (novia[p]) c[p + (size_t)l * W * Ht] |= 2; if (plane[p]) c[p + (size_t)l * W * Ht] |= 16; }
    for (size_t i = 0; i < N; i++) if ((c[i] & 4) && !(c[i] & 1)) { d[i] = 0; push(0, i); }
    static const int DX[8] = {1, -1, 0, 0, 1, 1, -1, -1}, DY[8] = {0, 0, 1, -1, 1, -1, 1, -1}; size_t end = N; int last = 0;
    while (hn) {
        he h = pop(); size_t i = h.n; if (h.f > d[i]) continue;
        if (c[i] & 8) { end = i; break; }
        if ((c[i] & 16) && !(c[i] & (2 | 64))) { end = i; last = 1; break; }
        size_t A = (size_t)W * Ht; int l = i / A, p = i % A, x = p % W, y = p / W;
        for (int k = 0; k < 8; k++) { int nx = x + DX[k], ny = y + DY[k]; if (nx < 0 || ny < 0 || nx >= W || ny >= Ht) continue; size_t j = l * A + (size_t)ny * W + nx; if (c[j] & 1) continue; float t = h.f + (k < 4 ? g : g * 1.41421f) + (c[j] & 32 ? price * g : 0); if (t < d[j] - 1e-6f) { d[j] = t; from[j] = i; push(t, j); } }
        if (!(c[i] & 2)) for (int q = 0; q < nl; q++) if (q != l) { size_t j = q * A + p; if (c[j] & 1) continue; float t = h.f + viacost + (c[i] & 64 ? price * .5f : 0); if (t < d[j] - 1e-6f) { d[j] = t; from[j] = i; push(t, j); } }
    }
    int n = 0; if (end < N) { for (long i = end; i >= 0 && n < maxout; i = from[i]) { size_t A = (size_t)W * Ht; out[3 * n] = x0 + (i % A) % W * g; out[3 * n + 1] = y0 + (i % A) / W * g; out[3 * n + 2] = lay[i / A]; n++; } if (last) n = -n; }
    free(c); free(d); free(from); return n;
}
// The same with a fee for each movable shape, and free use of vias of the same net; called by memroute.py
// bits of a cell: 1 no track, 2 no via, 4 start, 8 goal, 16 a via here reaches the supply layer. soft[]: cost of going over a track that could be moved
int maze2(int ns, const shape *S, const float *fee, int nl, const int *lay, double x0, double y0, int W, int Ht, double g, double w, double vd, double clr, double hole, const uint8_t *plane, const uint8_t *novia, double viacost, int maxout, double *out) {
    size_t N = (size_t)W * Ht * nl; uint8_t *c = calloc(N, 1); float *d = malloc(N * sizeof(float)), *tf = calloc(N, sizeof(float)), *vf = calloc((size_t)W * Ht, sizeof(float)); int32_t *from = malloc(N * sizeof(int32_t)); hn = 0;
    for (size_t i = 0; i < N; i++) { d[i] = 1e9f; from[i] = -1; }
    for (int k = 0; k < ns; k++) {
        const shape *s = S + k; double R = s->r + clr + fmax(vd, w) / 2 + .3; int a = (fmin(s->x0, s->x1) - R - x0) / g, b = (fmax(s->x0, s->x1) + R - x0) / g + 1, e = (fmin(s->y0, s->y1) - R - y0) / g, f = (fmax(s->y0, s->y1) + R - y0) / g + 1;
        a = a < 0 ? 0 : a; e = e < 0 ? 0 : e; b = b >= W ? W - 1 : b; f = f >= Ht ? Ht - 1 : f;
        for (int y = e; y <= f; y++) for (int x = a; x <= b; x++) {
            double q = dist(s, x0 + x * g, y0 + y * g); size_t p = (size_t)y * W + x;
            if (s->net == 3) { if (q < hole) for (int l = 0; l < nl; l++) c[p + (size_t)l * W * Ht] |= 2; continue; }
            if (s->net == 0) { if (q < clr + vd / 2) for (int l = 0; l < nl; l++) c[p + (size_t)l * W * Ht] |= 2; if (q < clr + w / 2) for (int l = 0; l < nl; l++) if (s->mask >> lay[l] & 1) c[p + (size_t)l * W * Ht] |= 1; }
            else if (s->net == 4) { if (q < clr + vd / 2) vf[p] = fmaxf(vf[p], fee[k]); if (q < clr + w / 2) for (int l = 0; l < nl; l++) if (s->mask >> lay[l] & 1) { float *z = tf + p + (size_t)l * W * Ht; *z = fmaxf(*z, fee[k]); } }
            else if (s->net == 5) { if (q < -s->r * .7) for (int l = 0; l < nl; l++) c[p + (size_t)l * W * Ht] |= 128; }           // a via of the same net: change layers here for nothing
            else if (q < -.03) for (int l = 0; l < nl; l++) if (s->mask >> lay[l] & 1) c[p + (size_t)l * W * Ht] |= s->net == 1 ? 4 : 8;
        }
    }
    for (size_t p = 0; p < (size_t)W * Ht; p++) for (int l = 0; l < nl; l++) { if (novia[p]) c[p + (size_t)l * W * Ht] |= 2; if (plane[p]) c[p + (size_t)l * W * Ht] |= 16; }
    for (size_t i = 0; i < N; i++) if ((c[i] & 4) && !(c[i] & 1)) { d[i] = 0; push(0, i); }
    static const int DX[8] = {1, -1, 0, 0, 1, 1, -1, -1}, DY[8] = {0, 0, 1, -1, 1, -1, 1, -1}; size_t end = N; int last = 0;
    while (hn) {
        he h = pop(); size_t i = h.n; if (h.f > d[i]) continue;
        if (c[i] & 8) { end = i; break; }
        if ((c[i] & 16) && !(c[i] & 2)) { end = i; last = 1; break; }
        size_t A = (size_t)W * Ht; int l = i / A, p = i % A, x = p % W, y = p / W;
        for (int k = 0; k < 8; k++) { int nx = x + DX[k], ny = y + DY[k]; if (nx < 0 || ny < 0 || nx >= W || ny >= Ht) continue; size_t j = l * A + (size_t)ny * W + nx; if (c[j] & 1) continue; float t = h.f + (k < 4 ? g : g * 1.41421f) + tf[j] * (float)g; if (t < d[j] - 1e-6f) { d[j] = t; from[j] = i; push(t, j); } }
        if (c[i] & 128) for (int q = 0; q < nl; q++) { size_t j = q * A + p; if (q != l && !(c[j] & 1) && h.f < d[j] - 1e-6f) { d[j] = h.f; from[j] = i; push(h.f, j); } }
        if (!(c[i] & 2)) for (int q = 0; q < nl; q++) if (q != l) { size_t j = q * A + p; if (c[j] & 1) continue; float t = h.f + viacost + vf[p] * .5f; if (t < d[j] - 1e-6f) { d[j] = t; from[j] = i; push(t, j); } }
    }
    int n = 0; if (end < N) { for (long i = end; i >= 0 && n < maxout; i = from[i]) { size_t A = (size_t)W * Ht; out[3 * n] = x0 + (i % A) % W * g; out[3 * n + 1] = y0 + (i % A) / W * g; out[3 * n + 2] = lay[i / A]; n++; } if (last) n = -n; }
    free(c); free(tf); free(vf); free(d); free(from); return n;
}
