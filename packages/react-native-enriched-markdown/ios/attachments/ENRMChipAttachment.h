#pragma once
#import "ENRMUIKit.h"

@class ENRMInlineChipConfig;

NS_ASSUME_NONNULL_BEGIN

/**
 * An inline chip drawn in place of a link: a pill carrying a small avatar (or
 * a glyph while the avatar loads, or when there is none) and a label, sized to
 * the surrounding font and sitting on its baseline. Which links become chips,
 * and what they show, comes from the `inlineChips` prop (see StyleConfig).
 */
@interface ENRMChipAttachment : NSTextAttachment

@property (nonatomic, readonly) ENRMInlineChipConfig *chip;

+ (instancetype)attachmentWithChip:(ENRMInlineChipConfig *)chip font:(UIFont *)font;

// Expand chips to linked labels for accessibility and clipboard exports.
+ (NSAttributedString *)textByExpandingChips:(NSAttributedString *)text;

@end

NS_ASSUME_NONNULL_END
