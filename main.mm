// main.mm — точка входа dylib: оверлей + тумблеры
#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#import <AudioToolbox/AudioToolbox.h>
#include <unistd.h>
#include "game.h"
#include "il2cpp_api.h"
#include "skins.h"
#include "skinmenu.h"

extern "C" void ESP_Draw(CGContextRef ctx, CGSize size);
extern "C" int  Stealth_Apply();

extern "C" int g_espMode = 1;   // 0 выкл | 1 боксы | 2 +скелет | 3 +снап-линии

// ------------------------------------------------------------------ overlay
@interface SRESPOverlay : UIView
@property (nonatomic, strong) CADisplayLink* link;
@end

@implementation SRESPOverlay

- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.backgroundColor = UIColor.clearColor;
        self.opaque = NO;
        self.userInteractionEnabled = NO;
        self.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    }
    return self;
}

- (void)tick:(CADisplayLink*)link {
    Game::Tick();
    Skins::Tick();
    [self setNeedsDisplay];
}

- (void)drawRect:(CGRect)rect {
    ESP_Draw(UIGraphicsGetCurrentContext(), rect.size);
}

@end

// ------------------------------------------------------------------ helpers
static SRESPOverlay* g_overlay = nil;

static UIWindow* KeyWindow(void) {
    UIApplication* app = UIApplication.sharedApplication;
    for (UIWindow* w in app.windows) {
        if (w.isKeyWindow) return w;
    }
    return app.windows.firstObject;
}

static UIView* HostView(void) {
    UIWindow* w = KeyWindow();
    if (!w) return nil;
    UIView* v = w.rootViewController.view;
    return v ?: w;
}

static void InstallOverlay(void) {
    if (g_overlay) return;
    UIView* host = HostView();
    if (!host) return;

    g_overlay = [[SRESPOverlay alloc] initWithFrame:host.bounds];
    [host addSubview:g_overlay];

    CADisplayLink* link = [CADisplayLink displayLinkWithTarget:g_overlay
                                                      selector:@selector(tick:)];
    link.preferredFramesPerSecond = 20;
    [link addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
    g_overlay.link = link;
}

static void CycleMode(void) {
    g_espMode = (g_espMode + 1) % 4;
    AudioServicesPlaySystemSound(1519); // лёгкий тап
}

// отдельный объект-приёмник жестов
@interface SRGestures : NSObject
@end
@implementation SRGestures
+ (instancetype)shared {
    static SRGestures* s = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ s = [SRGestures new]; });
    return s;
}
- (void)toggle:(UITapGestureRecognizer*)g {
    if (g.state == UIGestureRecognizerStateEnded) CycleMode();
}
@end

static void AddGesture(void) {
    UIWindow* w = KeyWindow();
    if (!w) return;
    UITapGestureRecognizer* tap =
        [[UITapGestureRecognizer alloc] initWithTarget:[SRGestures shared]
                                                action:@selector(toggle:)];
    tap.numberOfTouchesRequired = 3;
    tap.numberOfTapsRequired = 2;
    tap.cancelsTouchesInView = NO;
    tap.delaysTouchesBegan = NO;
    tap.delaysTouchesEnded = NO;
    [w addGestureRecognizer:tap];
}

// ------------------------------------------------------------------ bootstrap
static void Bootstrap(void) {
    // ждём, пока Unity поднимет il2cpp
    for (int i = 0; i < 1200; i++) {
        if (il2::Resolve()) break;
        usleep(100 * 1000);
    }
    if (!il2::Ready()) return;

    // ждём загрузку игровых классов (метаданные читаются не сразу)
    bool ok = false;
    for (int i = 0; i < 600; i++) {
        if (Game::Init()) { ok = true; break; }
        usleep(200 * 1000);
    }
    if (!ok) return;

    Stealth_Apply();

    // скинченджер поднимаем в фоне — оверлей ESP не должен ждать
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        for (int i = 0; i < 900; i++) {
            if (Skins::Init()) break;
            usleep(200 * 1000);
        }
        NSLog(@"[SRSKIN] init %s", Skins::Ready() ? "ok" : "failed");
    });

    dispatch_async(dispatch_get_main_queue(), ^{
        InstallOverlay();
        AddGesture();
        SRSkinMenu_Install();
        // страховка: если оверлей перекрыли — вернуть наверх
        [NSTimer scheduledTimerWithTimeInterval:2.0 repeats:YES block:^(NSTimer* t) {
            UIView* host = HostView();
            if (!host) { g_overlay = nil; InstallOverlay(); return; }
            if (g_overlay && g_overlay.superview != host) {
                [g_overlay removeFromSuperview];
                [host addSubview:g_overlay];
            } else if (g_overlay && g_overlay.superview == host) {
                [host bringSubviewToFront:g_overlay];
            } else {
                InstallOverlay();
            }
        }];
    });
}

__attribute__((constructor))
static void SRESPEntry(void) {
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        Bootstrap();
    });
}
