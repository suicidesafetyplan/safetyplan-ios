#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// Reads a plan saved by Safety Plan 1.5 or 1.6 with Realm. Give it a COPY: Realm rewrites the file it opens.
///
/// This is Objective-C, without model classes, on purpose. Realm throws Objective-C exceptions that Swift can't
/// catch. And with Swift model classes it opened old files, counted every row, and gave back empty text.
/// The columns are taken from the file itself.
@interface LegacyRealmReader : NSObject

/// Rows of `RLMSafetyPlanItem` ("id", "name", "type") and `RLMPersonalContact` ("id", "name", "number"), under
/// "items" and "contacts". Fails, rather than returning less, if a table or column is missing or of another
/// type, or if any row reads back with less text than the file holds.
+ (nullable NSDictionary<NSString *, NSArray<NSDictionary<NSString *, id> *> *> *)readCopyAtURL:(NSURL *)url
                                                                                          error:(NSError **)error;

/// Whether a table with `rows` rows, of which the file says `withText` have text in a column, was read back
/// whole. Separate so that a test can prove it catches blank text.
+ (BOOL)rows:(NSArray<NSDictionary<NSString *, id> *> *)rows
     haveCount:(NSUInteger)count
      withText:(NSUInteger)withText
         under:(NSString *)key;

@end

NS_ASSUME_NONNULL_END
