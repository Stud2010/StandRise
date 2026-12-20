// esp.mm — отрисовка оверлея (UIKit/CoreGraphics, без Metal-хуков)
#import <UIKit/UIKit.h>
#include <math.h>
#include "game.h"

extern "C" int g_espMode;      // 0 выкл, 1 боксы, 2 +скелет, 3 +снап-линии

static const int kPairs[][2] = {
    {B_HEAD, B_NECK}, {B_NECK, B_SPINE2}, {B_SPINE2, B_SPINE1}, {B_SPINE1, B_HIP},
    {B_SPINE2, B_LSHOULDER}, {B_LSHOULDER, B_LUPPERARM}, {B_LUPPERARM, B_LFOREARM}, {B_LFOREARM, B_LHAND},
    {B_SPINE2, B_RSHOULDER}, {B_RSHOULDER, B_RUPPERARM}, {B_RUPPERARM, B_RFOREARM}, {B_RFOREARM, B_RHAND},
    {B_HIP, B_LTHIGH}, {B_LTHIGH, B_LCALF}, {B_LCALF, B_LFOOT},
    {B_HIP, B_RTHIGH}, {B_RTHIGH, B_RCALF}, {B_RCALF, B_RFOOT},
};

static inline CGPoint ToUI(float ux, float uy, float sx, float sy, float sh) {
    return CGPointMake(ux * sx, (sh - uy) * sy);
}

extern "C" void ESP_Draw(CGContextRef ctx, CGSize size) {
    if (g_espMode <= 0) return;

    const std::vector<Entity>& ents = Game::Entities();
    if (ents.empty()) return;

    int uw = Game::ScreenW(), uh = Game::ScreenH();
    if (uw <= 0 || uh <= 0) return;

    float sx = size.width  / (float)uw;
    float sy = size.height / (float)uh;

    UIGraphicsPushContext(ctx);
    CGContextSetLineWidth(ctx, 1.4f);

    for (const Entity& e : ents) {
        if (!e.valid) continue;
        if (e.dist > 400.f) continue;

        float hx, hy;
        if (!Game::WorldToScreen(e.bone[B_HEAD], hx, hy)) continue;

        if (!e.boneOk[B_LFOOT] && !e.boneOk[B_RFOOT]) continue;
        Vector3 footW  = e.boneOk[B_LFOOT]  ? e.bone[B_LFOOT]  : e.bone[B_RFOOT];
        Vector3 footW2 = e.boneOk[B_RFOOT] ? e.bone[B_RFOOT] : footW;
        footW.x = (footW.x + footW2.x) * 0.5f;
        footW.y = (footW.y + footW2.y) * 0.5f;
        footW.z = (footW.z + footW2.z) * 0.5f;

        float fx, fy;
        if (!Game::WorldToScreen(footW, fx, fy)) continue;

        CGPoint head = ToUI(hx, hy, sx, sy, (float)uh);
        CGPoint foot = ToUI(fx, fy, sx, sy, (float)uh);

        float boxH = fabsf(foot.y - head.y) * 1.18f;
        if (boxH < 8.f || boxH > size.height * 1.5f) continue;
        float boxW = boxH * 0.42f;

        float top    = head.y - boxH * 0.12f;
        float left   = head.x - boxW * 0.5f;

        UIColor* col = [UIColor colorWithRed:1.0 green:0.22 blue:0.18 alpha:0.95];

        // бокс
        CGContextSetStrokeColorWithColor(ctx, col.CGColor);
        CGContextStrokeRect(ctx, CGRectMake(left, top, boxW, boxH));

        // дистанция
        NSString* dstr = [NSString stringWithFormat:@"%.0f m", e.dist];
        NSDictionary* attrs = @{ NSFontAttributeName: [UIFont boldSystemFontOfSize:11],
                                 NSForegroundColorAttributeName: col };
        [dstr drawAtPoint:CGPointMake(left, top - 14) withAttributes:attrs];

        if (g_espMode >= 2) {
            // скелет
            CGContextSetStrokeColorWithColor(ctx,
                [UIColor colorWithRed:1 green:1 blue:1 alpha:0.85].CGColor);
            for (auto& p : kPairs) {
                if (!e.boneOk[p[0]] || !e.boneOk[p[1]]) continue;
                float ax, ay, bx, by;
                if (!Game::WorldToScreen(e.bone[p[0]], ax, ay)) continue;
                if (!Game::WorldToScreen(e.bone[p[1]], bx, by)) continue;
                CGPoint a = ToUI(ax, ay, sx, sy, (float)uh);
                CGPoint b = ToUI(bx, by, sx, sy, (float)uh);
                CGContextMoveToPoint(ctx, a.x, a.y);
                CGContextAddLineToPoint(ctx, b.x, b.y);
            }
            CGContextStrokePath(ctx);

            // точка головы
            CGContextSetFillColorWithColor(ctx, col.CGColor);
            CGContextFillEllipseInRect(ctx, CGRectMake(head.x - 2.5, head.y - 2.5, 5, 5));
        }

        if (g_espMode >= 3) {
            CGContextSetStrokeColorWithColor(ctx,
                [UIColor colorWithRed:0.2 green:0.9 blue:1.0 alpha:0.6].CGColor);
            CGContextMoveToPoint(ctx, size.width * 0.5f, size.height);
            CGContextAddLineToPoint(ctx, head.x, head.y);
            CGContextStrokePath(ctx);
        }
    }

    UIGraphicsPopContext();
}
