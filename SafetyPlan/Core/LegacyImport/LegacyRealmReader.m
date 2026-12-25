#import "LegacyRealmReader.h"
#import <Realm/Realm.h>
#import <Realm/RLMRealm_Dynamic.h>
#import <Realm/RLMRealmConfiguration_Private.h>

@implementation LegacyRealmReader

static NSError *Problem(NSString *text) {
    return [NSError errorWithDomain:@"LegacyRealmReader" code:1 userInfo:@{NSLocalizedDescriptionKey: text}];
}

+ (nullable NSDictionary *)readCopyAtURL:(NSURL *)url error:(NSError **)error {
    NSError *problem = nil;
    NSDictionary *result = nil;
    // The pool closes the database. The error must outlive it, so it is handed over afterwards.
    @autoreleasepool {
        @try {
            result = [self read:url error:&problem];
        } @catch (NSException *exception) {
            problem = Problem([NSString stringWithFormat:@"%@: %@", exception.name, exception.reason]);
        }
    }
    if (!result && error) { *error = problem ?: Problem(@"Unknown"); }
    return result;
}

+ (nullable NSDictionary *)read:(NSURL *)url error:(NSError **)error {
    // Realm would turn an empty file into a new, empty database.
    uint64_t version = [RLMRealm schemaVersionAtURL:url encryptionKey:nil error:error];
    if (version == RLMNotVersioned) {
        if (!*error) { *error = Problem(@"Not a database with a plan in it"); }
        return nil;
    }

    RLMRealmConfiguration *configuration = [[RLMRealmConfiguration alloc] init];
    configuration.fileURL = url;
    configuration.dynamic = YES; // Use the file's own columns.
    configuration.schemaVersion = version;
    RLMRealm *realm = [RLMRealm realmWithConfiguration:configuration error:error];
    if (!realm) { return nil; }

    NSArray *items = [self rowsOf:@"RLMSafetyPlanItem" in:realm
                             text:@{@"id": @"id", @"name": @"name"} number:@{@"type": @"safetyPlanItemTypeId"} error:error];
    if (!items) { return nil; }
    NSArray *contacts = [self rowsOf:@"RLMPersonalContact" in:realm
                                text:@{@"id": @"id", @"name": @"name", @"number": @"contactNumber"} number:@{} error:error];
    if (!contacts) { return nil; }
    return @{@"items": items, @"contacts": contacts};
}

/// `text` and `number` give each result key its column.
+ (nullable NSArray *)rowsOf:(NSString *)table
                          in:(RLMRealm *)realm
                        text:(NSDictionary<NSString *, NSString *> *)text
                      number:(NSDictionary<NSString *, NSString *> *)number
                       error:(NSError **)error {
    RLMObjectSchema *schema = [realm.schema schemaForClassName:table];
    if (!schema) {
        *error = Problem([table stringByAppendingString:@" is missing"]);
        return nil;
    }
    for (NSString *column in [text.allValues arrayByAddingObjectsFromArray:number.allValues]) {
        RLMProperty *property = [schema objectForKeyedSubscript:column];
        RLMPropertyType wanted = [text.allValues containsObject:column] ? RLMPropertyTypeString : RLMPropertyTypeInt;
        if (!property || property.type != wanted || property.array || property.set || property.dictionary) {
            *error = Problem([NSString stringWithFormat:@"%@.%@ is missing or of another type", table, column]);
            return nil;
        }
    }

    RLMResults<RLMObject *> *found = [realm allObjects:table];
    NSMutableArray *rows = [NSMutableArray array];
    for (RLMObject *object in found) {
        NSMutableDictionary *row = [NSMutableDictionary dictionary];
        for (NSString *key in text) {
            id value = object[text[key]];
            if (value && ![value isKindOfClass:NSString.class]) {
                *error = Problem([NSString stringWithFormat:@"%@.%@ isn't text", table, text[key]]);
                return nil;
            }
            row[key] = value ?: @"";
        }
        for (NSString *key in number) {
            id value = object[number[key]];
            if (![value isKindOfClass:NSNumber.class]) {
                *error = Problem([NSString stringWithFormat:@"%@.%@ isn't a number", table, number[key]]);
                return nil;
            }
            row[key] = value;
        }
        [rows addObject:row];
    }

    // Ask the database itself how many rows have text, and compare with what came out.
    for (NSString *key in text) {
        // 1.6 made these columns without null, and Realm refuses to compare such a column with nil.
        BOOL canBeNull = [schema objectForKeyedSubscript:text[key]].optional;
        NSString *hasText = [NSString stringWithFormat:canBeNull ? @"%1$@ != nil AND %1$@ != ''" : @"%1$@ != ''", text[key]];
        NSUInteger withText = [found objectsWithPredicate:[NSPredicate predicateWithFormat:hasText]].count;
        if (![self rows:rows haveCount:found.count withText:withText under:key]) {
            *error = Problem([NSString stringWithFormat:@"%@.%@ read back incomplete", table, text[key]]);
            return nil;
        }
    }
    return rows;
}

+ (BOOL)rows:(NSArray<NSDictionary *> *)rows haveCount:(NSUInteger)count withText:(NSUInteger)withText under:(NSString *)key {
    if (rows.count != count) { return NO; }
    NSUInteger read = 0;
    for (NSDictionary *row in rows) {
        if ([row[key] length] > 0) { read++; }
    }
    return read == withText;
}

@end
