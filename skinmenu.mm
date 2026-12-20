// skinmenu.mm — плавающая кнопка «SKIN» + панель выбора скина
#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#include <vector>
#include <string.h>
#include <stdio.h>
#include "skinmenu.h"
#include "skins.h"
#include "skins_data.h"

// ---------------------------------------------------------------- helpers
static UIWindow* KeyWindow(void) {
    UIApplication* app = UIApplication.sharedApplication;
    for (UIWindow* w in app.windows) if (w.isKeyWindow) return w;
    return app.windows.firstObject;
}
static UIView* HostView(void) {
    UIWindow* w = KeyWindow();
    if (!w) return nil;
    UIView* v = w.rootViewController.view;
    return v ?: w;
}

// оружие, у которого вообще есть скины
static std::vector<int> g_weapons;

static void BuildWeaponList(void) {
    g_weapons.clear();
    for (int i = 0; i < kWeaponCount; i++) {
        int id = kWeapons[i].id;
        if (id <= 0) continue;
        if (!Skins::WeaponHasSkins(id)) continue;
        g_weapons.push_back(id);
    }
}

// ---------------------------------------------------------------- UI
@interface SRSkinUI : NSObject
@property (nonatomic, strong) UIButton*     fab;
@property (nonatomic, strong) UIView*       panel;
@property (nonatomic, strong) UIScrollView* scroll;
@property (nonatomic, strong) UILabel*      weaponLabel;
@property (nonatomic, strong) UILabel*      statusLabel;
@property (nonatomic, strong) UIButton*     modeBtn;
@property (nonatomic, assign) int           wpnIdx;
@property (nonatomic, assign) BOOL          open;

- (UIButton*)makeFab;
- (void)rebuildList;
- (void)tickUI;
@end

@implementation SRSkinUI

+ (instancetype)shared {
    static SRSkinUI* s = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ s = [SRSkinUI new]; });
    return s;
}

- (int)currentWeaponId {
    if (g_weapons.empty()) return -1;
    if (self.wpnIdx < 0 || self.wpnIdx >= (int)g_weapons.size()) self.wpnIdx = 0;
    return g_weapons[self.wpnIdx];
}

// -------------------------------------------------------------- fab
- (UIButton*)makeFab {
    UIButton* b = [UIButton buttonWithType:UIButtonTypeCustom];
    b.frame = CGRectMake(16, 120, 56, 56);
    b.backgroundColor = [UIColor colorWithWhite:0.08 alpha:0.78];
    b.layer.cornerRadius = 28;
    b.layer.borderWidth = 1.0;
    b.layer.borderColor = [UIColor colorWithRed:0.25 green:0.85 blue:0.55 alpha:0.9].CGColor;
    b.titleLabel.font = [UIFont boldSystemFontOfSize:13];
    [b setTitle:@"SKIN" forState:UIControlStateNormal];
    [b setTitleColor:[UIColor colorWithRed:0.3 green:1.0 blue:0.6 alpha:1.0]
            forState:UIControlStateNormal];
    [b addTarget:self action:@selector(togglePanel) forControlEvents:UIControlEventTouchUpInside];

    UIPanGestureRecognizer* pan = [[UIPanGestureRecognizer alloc] initWithTarget:self
                                                                        action:@selector(panFab:)];
    [b addGestureRecognizer:pan];
    return b;
}

- (void)panFab:(UIPanGestureRecognizer*)g {
    UIView* v = g.view;
    CGPoint p = [g translationInView:v.superview];
    v.center = CGPointMake(v.center.x + p.x, v.center.y + p.y);
    [g setTranslation:CGPointZero inView:v.superview];
    if (g.state == UIGestureRecognizerStateEnded) {
        // не даём улететь за экран
        UIView* host = v.superview;
        if (host) {
            CGFloat maxX = host.bounds.size.width  - v.bounds.size.width  / 2 - 4;
            CGFloat maxY = host.bounds.size.height - v.bounds.size.height / 2 - 4;
            v.center = CGPointMake(MAX(20, MIN(maxX, v.center.x)),
                                   MAX(40, MIN(maxY, v.center.y)));
        }
    }
}

// -------------------------------------------------------------- panel
- (void)buildPanelIfNeeded {
    if (self.panel) return;
    UIView* host = HostView();
    if (!host) return;

    CGFloat W = MIN(330.0, host.bounds.size.width - 20);
    CGFloat H = MIN(520.0, host.bounds.size.height - 90);
    CGRect f  = CGRectMake((host.bounds.size.width - W) / 2,
                           (host.bounds.size.height - H) / 2, W, H);

    UIView* p = [[UIView alloc] initWithFrame:f];
    p.backgroundColor = [UIColor colorWithWhite:0.06 alpha:0.94];
    p.layer.cornerRadius = 14;
    p.layer.borderWidth = 1.0;
    p.layer.borderColor = [UIColor colorWithWhite:0.35 alpha:0.8].CGColor;
    p.hidden = YES;
    p.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin | UIViewAutoresizingFlexibleRightMargin |
                         UIViewAutoresizingFlexibleTopMargin | UIViewAutoresizingFlexibleBottomMargin;

    // заголовок
    UILabel* title = [[UILabel alloc] initWithFrame:CGRectMake(12, 8, W - 60, 22)];
    title.text = @"СКИНЧЕНДЖЕР";
    title.textColor = [UIColor whiteColor];
    title.font = [UIFont boldSystemFontOfSize:15];
    [p addSubview:title];

    UIButton* close = [UIButton buttonWithType:UIButtonTypeCustom];
    close.frame = CGRectMake(W - 42, 6, 34, 26);
    [close setTitle:@"✕" forState:UIControlStateNormal];
    [close setTitleColor:[UIColor colorWithWhite:0.8 alpha:1] forState:UIControlStateNormal];
    close.titleLabel.font = [UIFont boldSystemFontOfSize:17];
    [close addTarget:self action:@selector(closePanel) forControlEvents:UIControlEventTouchUpInside];
    [p addSubview:close];

    // выбор оружия
    UIButton* prev = [UIButton buttonWithType:UIButtonTypeCustom];
    prev.frame = CGRectMake(10, 34, 40, 34);
    [prev setTitle:@"◀" forState:UIControlStateNormal];
    [prev setTitleColor:[UIColor colorWithRed:0.3 green:1.0 blue:0.6 alpha:1] forState:UIControlStateNormal];
    [prev addTarget:self action:@selector(prevWeapon) forControlEvents:UIControlEventTouchUpInside];
    [p addSubview:prev];

    UILabel* wl = [[UILabel alloc] initWithFrame:CGRectMake(54, 34, W - 108, 34)];
    wl.textColor = [UIColor colorWithRed:0.3 green:1.0 blue:0.6 alpha:1];
    wl.font = [UIFont boldSystemFontOfSize:15];
    wl.textAlignment = NSTextAlignmentCenter;
    wl.text = @"—";
    [p addSubview:wl];
    self.weaponLabel = wl;

    UIButton* next = [UIButton buttonWithType:UIButtonTypeCustom];
    next.frame = CGRectMake(W - 50, 34, 40, 34);
    [next setTitle:@"▶" forState:UIControlStateNormal];
    [next setTitleColor:[UIColor colorWithRed:0.3 green:1.0 blue:0.6 alpha:1] forState:UIControlStateNormal];
    [next addTarget:self action:@selector(nextWeapon) forControlEvents:UIControlEventTouchUpInside];
    [p addSubview:next];

    // список скинов
    UIScrollView* sc = [[UIScrollView alloc] initWithFrame:CGRectMake(8, 74, W - 16, H - 152)];
    sc.backgroundColor = [UIColor colorWithWhite:0.12 alpha:0.7];
    sc.layer.cornerRadius = 8;
    [p addSubview:sc];
    self.scroll = sc;

    // низ: режим / сброс
    UIButton* mode = [UIButton buttonWithType:UIButtonTypeCustom];
    mode.frame = CGRectMake(8, H - 70, (W - 24) / 2, 32);
    mode.backgroundColor = [UIColor colorWithWhite:0.2 alpha:0.95];
    mode.layer.cornerRadius = 8;
    mode.titleLabel.font = [UIFont boldSystemFontOfSize:12];
    [mode setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    [mode setTitle:@"ТОЛЬКО Я" forState:UIControlStateNormal];
    [mode addTarget:self action:@selector(toggleMode) forControlEvents:UIControlEventTouchUpInside];
    [p addSubview:mode];
    self.modeBtn = mode;

    UIButton* reset = [UIButton buttonWithType:UIButtonTypeCustom];
    reset.frame = CGRectMake(8 + (W - 24) / 2 + 8, H - 70, (W - 24) / 2, 32);
    reset.backgroundColor = [UIColor colorWithWhite:0.2 alpha:0.95];
    reset.layer.cornerRadius = 8;
    reset.titleLabel.font = [UIFont boldSystemFontOfSize:12];
    [reset setTitleColor:[UIColor colorWithRed:1.0 green:0.6 blue:0.4 alpha:1] forState:UIControlStateNormal];
    [reset setTitle:@"СБРОС" forState:UIControlStateNormal];
    [reset addTarget:self action:@selector(resetSkins) forControlEvents:UIControlEventTouchUpInside];
    [p addSubview:reset];

    UILabel* st = [[UILabel alloc] initWithFrame:CGRectMake(10, H - 34, W - 20, 28)];
    st.textColor = [UIColor colorWithWhite:0.65 alpha:1];
    st.font = [UIFont systemFontOfSize:10];
    st.numberOfLines = 2;
    st.text = @"…";
    [p addSubview:st];
    self.statusLabel = st;

    [host addSubview:p];
    self.panel = p;
}

- (void)rebuildList {
    if (g_weapons.empty()) BuildWeaponList();
    if (!self.scroll) return;
    for (UIView* v in [self.scroll.subviews copy]) [v removeFromSuperview];

    int wpn = [self currentWeaponId];
    self.weaponLabel.text = (wpn > 0)
        ? [NSString stringWithFormat:@"%s  (%d)", Skins::WeaponName(wpn), wpn]
        : @"—";

    if (wpn <= 0) {
        self.scroll.contentSize = CGSizeMake(0, 0);
        return;
    }

    auto list = Skins::SkinsForWeapon(wpn);
    CGFloat w = self.scroll.bounds.size.width - 8;
    CGFloat y = 4;
    int sel = Skins::Selected(wpn);

    for (size_t i = 0; i < list.size(); i++) {
        const SkinEntry* e = list[i];
        UIButton* b = [UIButton buttonWithType:UIButtonTypeCustom];
        b.frame = CGRectMake(4, y, w, 34);
        b.tag = e->id;
        b.backgroundColor = (e->id == sel)
            ? [UIColor colorWithRed:0.16 green:0.45 blue:0.3 alpha:1]
            : [UIColor colorWithWhite:0.18 alpha:1];
        b.layer.cornerRadius = 6;
        b.titleLabel.font = [UIFont systemFontOfSize:13];
        b.titleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        b.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeft;
        b.contentEdgeInsets = UIEdgeInsetsMake(0, 10, 0, 8);
        [b setTitle:[NSString stringWithFormat:@"%s", e->name] forState:UIControlStateNormal];
        [b setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
        [b addTarget:self action:@selector(pickSkin:) forControlEvents:UIControlEventTouchUpInside];
        [self.scroll addSubview:b];
        y += 38;
    }
    self.scroll.contentSize = CGSizeMake(0, y + 4);

    // запомнить оружие в руках, если список ещё не двигали
    if (Skins::CurrentWeapon() > 0 &&
        self.weaponLabel.text.length && ![self.weaponLabel.text isEqualToString:@"—"]) {
        // ничего не делаем — пользователь сам листает
    }
}

- (void)pickSkin:(UIButton*)b {
    int wpn = [self currentWeaponId];
    if (wpn <= 0) return;
    Skins::Select(wpn, (int)b.tag);
    [self rebuildList];
    UIImpactFeedbackGenerator* h = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight];
    [h impactOccurred];
}

- (void)prevWeapon {
    if (g_weapons.empty()) return;
    self.wpnIdx = (self.wpnIdx - 1 + (int)g_weapons.size()) % (int)g_weapons.size();
    [self rebuildList];
}
- (void)nextWeapon {
    if (g_weapons.empty()) return;
    self.wpnIdx = (self.wpnIdx + 1) % (int)g_weapons.size();
    [self rebuildList];
}
- (void)resetSkins {
    int wpn = [self currentWeaponId];
    if (wpn > 0) Skins::ClearWeapon(wpn); else Skins::ResetAll();
    [self rebuildList];
}
- (void)toggleMode {
    Skins::SetOnlyMe(!Skins::OnlyMe());
    [self.modeBtn setTitle:(Skins::OnlyMe() ? @"ТОЛЬКО Я" : @"ВСЕ ИГРОКИ")
                  forState:UIControlStateNormal];
}

- (void)togglePanel {
    BuildWeaponList();          // каталог игры мог подняться позже установки меню
    if (self.wpnIdx >= (int)g_weapons.size()) self.wpnIdx = 0;
    [self buildPanelIfNeeded];
    if (!self.panel) return;
    self.open = !self.open;
    self.panel.hidden = !self.open;
    if (self.open) {
        // стартуем с оружия в руках
        int cur = Skins::CurrentWeapon();
        if (cur > 0) {
            for (size_t i = 0; i < g_weapons.size(); i++)
                if (g_weapons[i] == cur) { self.wpnIdx = (int)i; break; }
        }
        [self.modeBtn setTitle:(Skins::OnlyMe() ? @"ТОЛЬКО Я" : @"ВСЕ ИГРОКИ")
                      forState:UIControlStateNormal];
        [self rebuildList];
        [self.panel.superview bringSubviewToFront:self.panel];
    }
}

- (void)closePanel {
    self.open = NO;
    if (self.panel) self.panel.hidden = YES;
}

- (void)tickUI {
    if (self.open && self.statusLabel) {
        self.statusLabel.text = [NSString stringWithFormat:@"%s", Skins::Status()];
    }
}

@end

// ---------------------------------------------------------------- entry
static SRSkinUI* g_ui = nil;

void SRSkinMenu_Install(void) {
    BuildWeaponList();
    dispatch_async(dispatch_get_main_queue(), ^{
        UIView* host = HostView();
        if (!host) return;
        g_ui = [SRSkinUI shared];
        if (!g_ui.fab) {
            g_ui.fab = [g_ui makeFab];
            [host addSubview:g_ui.fab];
        }
        // держим кнопку наверху, если оверлей/UI перерисовали иерархию
        [NSTimer scheduledTimerWithTimeInterval:1.5 repeats:YES block:^(NSTimer* t) {
            UIView* h = HostView();
            if (!h || !g_ui) return;
            if (g_ui.fab && g_ui.fab.superview != h) { [g_ui.fab removeFromSuperview]; [h addSubview:g_ui.fab]; }
            if (g_ui.panel && g_ui.open && g_ui.panel.superview != h) {
                [g_ui.panel removeFromSuperview]; [h addSubview:g_ui.panel];
            }
            [h bringSubviewToFront:g_ui.fab];
        }];
        [NSTimer scheduledTimerWithTimeInterval:0.5 repeats:YES block:^(NSTimer* t) {
            [g_ui tickUI];
        }];
        NSLog(@"[SRSKIN] menu installed, weapons=%d", (int)g_weapons.size());
    });
}

void SRSkinMenu_Tick(void) { /* подписи обновляет свой таймер — здесь пусто */ }
