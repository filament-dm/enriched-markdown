#import "ENRMChipAttachment.h"
#import "ENRMImageDownloader.h"
#import "RuntimeKeys.h"
#import "StyleConfig.h"
#import <objc/runtime.h>

// Geometry mirrors the app's MentionChip: 6pt lead, 14pt avatar, 6pt gap,
// 8pt trail, a 200pt cap on the label, pill height = 1.25 * fontSize.
static const CGFloat kChipPadLeft = 6.0;
static const CGFloat kChipPadRight = 8.0;
static const CGFloat kChipGap = 6.0;
static const CGFloat kChipAvatar = 14.0;
static const CGFloat kChipPillHeightFactor = 1.25;
static const CGFloat kChipMaxLabelWidth = 200.0;
static const CGFloat kChipSquircleRadius = 3.0;
static const CGFloat kChipGlyphFontSize = 10.0;

@interface ENRMChipAttachment ()
@property (nonatomic, strong) ENRMInlineChipConfig *chip;
@property (nonatomic, strong) UIFont *font;
@property (nonatomic, strong, nullable) UIImage *avatarImage;
@property (nonatomic, strong, nullable) UIImage *rendered;
@property (nonatomic, assign) CGSize chipSize;
@property (nonatomic, assign) CGFloat labelWidth;
@property (nonatomic, assign) CGFloat padV;
@property (nonatomic, weak) NSTextContainer *textContainer;
@end

@implementation ENRMChipAttachment

+ (NSAttributedString *)textByExpandingChips:(NSAttributedString *)text
{
  NSMutableAttributedString *expanded = [text mutableCopy];
  [text enumerateAttribute:NSAttachmentAttributeName
                   inRange:NSMakeRange(0, text.length)
                   options:NSAttributedStringEnumerationReverse
                usingBlock:^(id value, NSRange range, BOOL *stop) {
                  if (![value isKindOfClass:ENRMChipAttachment.class]) {
                    return;
                  }
                  ENRMInlineChipConfig *chip = ((ENRMChipAttachment *)value).chip;
                  NSMutableDictionary *attributes = [[text attributesAtIndex:range.location effectiveRange:nil] mutableCopy];
                  [attributes removeObjectForKey:NSAttachmentAttributeName];
                  attributes[NSLinkAttributeName] = chip.href;
                  NSAttributedString *label = [[NSAttributedString alloc] initWithString:chip.label attributes:attributes];
                  [expanded replaceCharactersInRange:range withAttributedString:label];
                }];
  return expanded;
}

+ (instancetype)attachmentWithChip:(ENRMInlineChipConfig *)chip font:(UIFont *)font
{
  ENRMChipAttachment *attachment = [[ENRMChipAttachment alloc] initWithData:nil ofType:nil];
  attachment.chip = chip;
  attachment.font = font ?: [UIFont systemFontOfSize:UIFont.systemFontSize];
  [attachment measure];
  if (chip.imageURL.length > 0) {
    [attachment loadAvatar];
  }
  return attachment;
}

#if !TARGET_OS_OSX

- (void)measure
{
  CGFloat ascent = self.font.ascender;
  CGFloat descent = -self.font.descender;
  CGFloat glyphHeight = ascent + descent;
  CGFloat width = ceil([self.chip.label sizeWithAttributes:@{NSFontAttributeName : self.font}].width);
  self.labelWidth = MIN(width, kChipMaxLabelWidth);
  CGFloat pillHeight = ceil(MAX(self.font.pointSize * kChipPillHeightFactor, kChipAvatar + 2.0));
  CGFloat height = MAX(pillHeight, ceil(glyphHeight));
  self.padV = MAX(0.0, (height - glyphHeight) / 2.0);
  self.chipSize =
      CGSizeMake(ceil(kChipPadLeft + kChipAvatar + kChipGap + self.labelWidth + kChipPadRight), height);
  // Origin below the baseline by the descent plus padV, so the label drawn
  // padV from the top shares the line's baseline.
  self.bounds = CGRectMake(0, -(descent + self.padV), self.chipSize.width, self.chipSize.height);
}

- (CGRect)attachmentBoundsForTextContainer:(NSTextContainer *)textContainer
                      proposedLineFragment:(CGRect)lineFragment
                             glyphPosition:(CGPoint)position
                            characterIndex:(NSUInteger)characterIndex
{
  self.textContainer = textContainer;
  return self.bounds;
}

- (UIImage *)imageForBounds:(CGRect)imageBounds
              textContainer:(NSTextContainer *)textContainer
             characterIndex:(NSUInteger)characterIndex
{
  self.textContainer = textContainer;
  return [self renderedImage];
}

- (UIImage *)renderedImage
{
  if (self.rendered) {
    return self.rendered;
  }
  ENRMInlineChipConfig *chip = self.chip;
  UIFont *font = self.font;
  UIImage *avatar = self.avatarImage;
  CGSize size = self.chipSize;
  CGFloat labelWidth = self.labelWidth;
  BOOL squircle = [chip.shape isEqualToString:@"squircle"];

  UIGraphicsImageRendererFormat *format = [UIGraphicsImageRendererFormat preferredFormat];
  format.opaque = NO;
  UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:size format:format];
  self.rendered = [renderer imageWithActions:^(UIGraphicsImageRendererContext *rendererContext) {
    CGContextRef ctx = rendererContext.CGContext;

    // The pill. A room or group chip keeps a tighter corner, concentric with
    // its squircle avatar; a person's chip is a full pill.
    CGRect pill = CGRectMake(0, 0, size.width, size.height);
    CGFloat pillRadius = squircle ? kChipSquircleRadius + kChipPadLeft / 2.0 : size.height / 2.0;
    [(chip.backgroundColor ?: [UIColor colorWithWhite:0.5 alpha:0.15]) setFill];
    [[UIBezierPath bezierPathWithRoundedRect:pill cornerRadius:pillRadius] fill];

    // The avatar, or a glyph on a tinted disc until (or instead of) one.
    CGRect avatarRect = CGRectMake(kChipPadLeft, (size.height - kChipAvatar) / 2.0, kChipAvatar, kChipAvatar);
    UIBezierPath *clip = squircle ? [UIBezierPath bezierPathWithRoundedRect:avatarRect cornerRadius:kChipSquircleRadius]
                                  : [UIBezierPath bezierPathWithOvalInRect:avatarRect];
    CGContextSaveGState(ctx);
    [clip addClip];
    if (avatar) {
      CGFloat scale = MAX(kChipAvatar / MAX(avatar.size.width, 1), kChipAvatar / MAX(avatar.size.height, 1));
      CGSize drawn = CGSizeMake(avatar.size.width * scale, avatar.size.height * scale);
      [avatar drawInRect:CGRectMake(CGRectGetMidX(avatarRect) - drawn.width / 2.0,
                                    CGRectGetMidY(avatarRect) - drawn.height / 2.0, drawn.width, drawn.height)];
    } else {
      [(chip.avatarBackgroundColor ?: [UIColor colorWithWhite:0.5 alpha:0.4]) setFill];
      UIRectFill(avatarRect);
      if (chip.glyphText.length > 0) {
        NSMutableParagraphStyle *centered = [[NSMutableParagraphStyle alloc] init];
        centered.alignment = NSTextAlignmentCenter;
        UIFont *glyphFont = [UIFont boldSystemFontOfSize:kChipGlyphFontSize];
        NSDictionary *glyphAttrs = @{
          NSFontAttributeName : glyphFont,
          NSForegroundColorAttributeName : chip.glyphColor ?: [UIColor whiteColor],
          NSParagraphStyleAttributeName : centered,
        };
        CGFloat glyphHeight = ceil(glyphFont.lineHeight);
        CGRect glyphRect = CGRectMake(avatarRect.origin.x, CGRectGetMidY(avatarRect) - glyphHeight / 2.0,
                                      avatarRect.size.width, glyphHeight);
        [chip.glyphText drawInRect:glyphRect withAttributes:glyphAttrs];
      }
    }
    CGContextRestoreGState(ctx);

    // The label, truncated with an ellipsis past the cap.
    NSMutableParagraphStyle *paragraph = [[NSMutableParagraphStyle alloc] init];
    paragraph.lineBreakMode = NSLineBreakByTruncatingTail;
    NSDictionary *labelAttrs = @{
      NSFontAttributeName : font,
      NSForegroundColorAttributeName : chip.color ?: [UIColor labelColor],
      NSParagraphStyleAttributeName : paragraph,
    };
    CGRect labelRect =
        CGRectMake(kChipPadLeft + kChipAvatar + kChipGap, self.padV, labelWidth, size.height - 2 * self.padV);
    [chip.label drawWithRect:labelRect
                     options:NSStringDrawingUsesLineFragmentOrigin | NSStringDrawingTruncatesLastVisibleLine
                  attributes:labelAttrs
                     context:nil];
  }];
  return self.rendered;
}

- (void)loadAvatar
{
  __weak typeof(self) weakSelf = self;
  [[ENRMImageDownloader shared] downloadURL:self.chip.imageURL
                                    headers:nil
                                 completion:^(UIImage *_Nullable image) { [weakSelf handleLoadedAvatar:image]; }];
}

- (void)handleLoadedAvatar:(UIImage *)image
{
  if (!image) {
    return;
  }
  // The downloader completes synchronously on cache hits, which can happen on
  // the render queue.
  if (!NSThread.isMainThread) {
    dispatch_async(dispatch_get_main_queue(), ^{ [self handleLoadedAvatar:image]; });
    return;
  }
  self.avatarImage = image;
  self.rendered = nil;
  [self refreshDisplay];
}

// Redraw the chip's character once the avatar is in. The size does not change,
// so this is a display invalidation only, never a relayout.
- (void)refreshDisplay
{
  if (!self.textContainer) {
    return;
  }
  UITextView *textView = objc_getAssociatedObject(self.textContainer, kTextViewKey);
  if (!textView) {
    return;
  }
  NSAttributedString *text = textView.textStorage;
  __block NSRange found = NSMakeRange(NSNotFound, 0);
  [text enumerateAttribute:NSAttachmentAttributeName
                   inRange:NSMakeRange(0, text.length)
                   options:0
                usingBlock:^(id value, NSRange range, BOOL *stop) {
                  if (value == self) {
                    found = range;
                    *stop = YES;
                  }
                }];
  if (found.location != NSNotFound) {
    [textView.layoutManager invalidateDisplayForCharacterRange:found];
  }
}

#else

- (void)measure
{
}
- (void)loadAvatar
{
}

#endif

@end
