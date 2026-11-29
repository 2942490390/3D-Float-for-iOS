//
//  FLWGlassSlider.m
//  3D Float for iOS
//

#import "FLWGlassSlider.h"
#import "FLWGlass.h"

@interface FLWGlassSlider ()
@property (nonatomic, strong) UILabel *titleLabel;
@property (nonatomic, strong) UILabel *valueLabel;
@property (nonatomic, strong) UIView *trackView;
@property (nonatomic, strong) UIView *fillView;
@property (nonatomic, strong) UIView *thumbView;
@property (nonatomic, strong) UIVisualEffectView *thumbGlass;
@end

@implementation FLWGlassSlider {
    BOOL _layoutDone;
}

- (instancetype)initWithFrame:(CGRect)frame {
    self = [super initWithFrame:frame];
    if (self) {
        _value = 0.5;
        _progress = 0.5;
        _glassThumb = YES;
        _tintColor = [UIColor colorWithRed:52/255.0 green:128/255.0 blue:240/255.0 alpha:1.0];

        _titleLabel = [[UILabel alloc] init];
        _titleLabel.font = [UIFont systemFontOfSize:11 weight:UIFontWeightMedium];
        _titleLabel.textColor = [UIColor colorWithWhite:0.18 alpha:1.0];
        [self addSubview:_titleLabel];

        _valueLabel = [[UILabel alloc] init];
        _valueLabel.font = [UIFont systemFontOfSize:11 weight:UIFontWeightSemibold];
        _valueLabel.textColor = _tintColor;
        _valueLabel.textAlignment = NSTextAlignmentRight;
        [self addSubview:_valueLabel];

        _trackView = [[UIView alloc] init];
        _trackView.backgroundColor = [UIColor colorWithWhite:0.55 alpha:0.28];
        _trackView.layer.cornerRadius = 2.0;
        [self addSubview:_trackView];

        _fillView = [[UIView alloc] init];
        _fillView.backgroundColor = _tintColor;
        _fillView.layer.cornerRadius = 2.0;
        [self addSubview:_fillView];

        [self buildThumb];
    }
    return self;
}

- (void)buildThumb {
    [_thumbView removeFromSuperview];
    _thumbView = [[UIView alloc] init];
    _thumbView.layer.cornerRadius = 11.0;
    _thumbView.layer.shadowColor = [UIColor blackColor].CGColor;
    _thumbView.layer.shadowOpacity = 0.18;
    _thumbView.layer.shadowRadius = 5.0;
    _thumbView.layer.shadowOffset = CGSizeMake(0, 2);

    if (_glassThumb && FLWGlassNativeAvailable()) {
        _thumbGlass = FLWGlassEffectView(FLWGlassStyleRegular, YES, nil);
        _thumbGlass.frame = _thumbView.bounds;
        _thumbGlass.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        [_thumbView addSubview:_thumbGlass];
        FLWApplyGlassHighlight(_thumbView, 11.0);
    } else {
        _thumbView.backgroundColor = [UIColor whiteColor];
        _thumbView.layer.borderWidth = 1.2;
        _thumbView.layer.borderColor = [UIColor colorWithRed:60/255.0 green:120/255.0 blue:220/255.0 alpha:0.5].CGColor;
    }
    [self addSubview:_thumbView];
}

- (void)setGlassThumb:(BOOL)glassThumb {
    if (_glassThumb != glassThumb) {
        _glassThumb = glassThumb;
        [self buildThumb];
        [self setNeedsLayout];
    }
}

- (void)setTintColor:(UIColor *)tintColor {
    _tintColor = tintColor;
    _fillView.backgroundColor = tintColor;
    _valueLabel.textColor = tintColor;
    [self setNeedsLayout];
}

- (void)setTitle:(NSString *)title {
    _title = [title copy];
    _titleLabel.text = title;
}

- (void)setValueText:(NSString *)valueText {
    _valueText = [valueText copy];
    _valueLabel.text = valueText;
}

- (void)setValue:(CGFloat)value {
    [self setValue:value animated:NO];
}

- (void)setProgress:(CGFloat)progress {
    [self setValue:progress animated:NO];
}

- (void)setValue:(CGFloat)value animated:(BOOL)animated {
    value = MAX(0.0, MIN(1.0, value));
    _value = value;
    _progress = value;
    void (^apply)(void) = ^{
        [self layoutSubviewsInternal];
    };
    if (animated) {
        [UIView animateWithDuration:0.25 delay:0
                            options:UIViewAnimationOptionCurveEaseOut animations:apply completion:nil];
    } else {
        apply();
    }
    [self sendActionsForControlEvents:UIControlEventValueChanged];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    _layoutDone = YES;
    [self layoutSubviewsInternal];
}

- (void)layoutSubviewsInternal {
    if (!_layoutDone) return;
    CGFloat w = self.bounds.size.width;
    CGFloat h = self.bounds.size.height;
    if (w <= 0 || h <= 0) return;

    _titleLabel.frame = CGRectMake(0, 0, w * 0.5, 16);
    _valueLabel.frame = CGRectMake(w * 0.5, 0, w * 0.5, 16);

    CGFloat trackY = 24.0;
    CGFloat trackH = 4.0;
    _trackView.frame = CGRectMake(2, trackY, w - 4, trackH);
    CGFloat kx = 2.0 + (w - 4.0) * _value;
    _fillView.frame = CGRectMake(2, trackY, MAX(0, kx - 2), trackH);
    _thumbView.frame = CGRectMake(kx - 11, trackY - 9, 22, 22);
    _thumbGlass.frame = _thumbView.bounds;
}

#pragma mark - 触摸

- (BOOL)beginTrackingWithTouch:(UITouch *)touch withEvent:(UIEvent *)event {
    [super beginTrackingWithTouch:touch withEvent:event];
    [self updateFromTouch:touch];
    return YES;
}

- (BOOL)continueTrackingWithTouch:(UITouch *)touch withEvent:(UIEvent *)event {
    [super continueTrackingWithTouch:touch withEvent:event];
    [self updateFromTouch:touch];
    return YES;
}

- (void)updateFromTouch:(UITouch *)touch {
    CGPoint p = [touch locationInView:self];
    CGFloat w = self.bounds.size.width - 4.0;
    if (w <= 0) return;
    [self setValue:(p.x - 2.0) / w animated:NO];
}

@end
