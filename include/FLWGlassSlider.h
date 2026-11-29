//
//  FLWGlassSlider.h
//  3D Float for iOS
//
//  液态玻璃滑块 —— 轨道 + 玻璃质感圆形 thumb。
//  用 UIVisualEffectView(FLWGlass) 做 thumb 的材质，拖动时原生玻璃会随手指折射。
//  同时支持「3D 面板内」的逐点投影坐标与「普通 UIView」两种使用方式。
//

#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

IB_DESIGNABLE
@interface FLWGlassSlider : UIControl

@property (nonatomic, assign) CGFloat value;          ///< 0.0 ~ 1.0
@property (nonatomic, assign) CGFloat progress;       ///< value 别名，便于绑定
@property (nonatomic, strong) UIColor *tintColor;      ///< 已填充轨道颜色
@property (nonatomic, copy) NSString *title;           ///< 左侧标签
@property (nonatomic, copy) NSString * _Nullable valueText; ///< 右侧数值文本（如 100%）
@property (nonatomic, assign) BOOL glassThumb;         ///< YES=原生液态玻璃 thumb

- (void)setValue:(CGFloat)value animated:(BOOL)animated;

@end

NS_ASSUME_NONNULL_END
