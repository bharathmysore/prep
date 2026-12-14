#import <Foundation/Foundation.h>
#import <AppKit/AppKit.h>
#import <PDFKit/PDFKit.h>
#import <CoreText/CoreText.h>
#import <CommonCrypto/CommonDigest.h>

static NSString * const Workspace = @"/Users/bmysoren/prep";
static NSString * const StageRoot = @"/private/tmp/ismash_lien_packet_stage";

static NSColor *Navy(void) {
    return [NSColor colorWithCalibratedRed:0.10 green:0.20 blue:0.36 alpha:1.0];
}

static NSColor *Muted(void) {
    return [NSColor colorWithCalibratedWhite:0.34 alpha:1.0];
}

static NSDictionary *TextAttributes(CGFloat size, BOOL bold, NSColor *color,
                                    CGFloat lineSpacing, CGFloat paragraphSpacing) {
    NSFont *font = bold ? [NSFont boldSystemFontOfSize:size] : [NSFont systemFontOfSize:size];
    NSMutableParagraphStyle *paragraph = [[NSMutableParagraphStyle alloc] init];
    paragraph.lineSpacing = lineSpacing;
    paragraph.paragraphSpacing = paragraphSpacing;
    paragraph.hyphenationFactor = 0.0;
    return @{
        NSFontAttributeName: font,
        NSForegroundColorAttributeName: color ?: NSColor.blackColor,
        NSParagraphStyleAttributeName: paragraph
    };
}

static void Append(NSMutableAttributedString *target, NSString *text,
                   CGFloat size, BOOL bold, NSColor *color,
                   CGFloat lineSpacing, CGFloat paragraphSpacing) {
    if (!text) return;
    NSAttributedString *part = [[NSAttributedString alloc]
        initWithString:text
        attributes:TextAttributes(size, bold, color, lineSpacing, paragraphSpacing)];
    [target appendAttributedString:part];
}

static void DrawLine(CGContextRef context, NSString *text, CGFloat x, CGFloat y,
                     CGFloat size, NSColor *color) {
    NSDictionary *attrs = TextAttributes(size, NO, color, 0, 0);
    NSAttributedString *attributed = [[NSAttributedString alloc] initWithString:text attributes:attrs];
    CTLineRef line = CTLineCreateWithAttributedString((__bridge CFAttributedStringRef)attributed);
    CGContextSetTextMatrix(context, CGAffineTransformIdentity);
    CGContextSetTextPosition(context, x, y);
    CTLineDraw(line, context);
    CFRelease(line);
}

static BOOL WriteAttributedPDF(NSAttributedString *content, NSString *path, NSString *header) {
    NSURL *url = [NSURL fileURLWithPath:path];
    CGRect mediaBox = CGRectMake(0, 0, 612, 792);
    CGDataConsumerRef consumer = CGDataConsumerCreateWithURL((__bridge CFURLRef)url);
    if (!consumer) return NO;
    CGContextRef context = CGPDFContextCreate(consumer, &mediaBox, NULL);
    CGDataConsumerRelease(consumer);
    if (!context) return NO;

    CTFramesetterRef framesetter = CTFramesetterCreateWithAttributedString(
        (__bridge CFAttributedStringRef)content);
    CFIndex location = 0;
    NSInteger pageNumber = 1;
    CFIndex totalLength = (CFIndex)content.length;

    do {
        CGPDFContextBeginPage(context, NULL);
        CGContextSaveGState(context);
        CGContextSetRGBFillColor(context, 1, 1, 1, 1);
        CGContextFillRect(context, mediaBox);

        DrawLine(context, header ?: @"iSmash Everett evidence packet", 54, 760, 8.5, Muted());
        CGContextSetStrokeColorWithColor(context, Navy().CGColor);
        CGContextSetLineWidth(context, 0.8);
        CGContextMoveToPoint(context, 54, 750);
        CGContextAddLineToPoint(context, 558, 750);
        CGContextStrokePath(context);
        DrawLine(context, [NSString stringWithFormat:@"Page %ld", (long)pageNumber], 500, 34, 8, Muted());

        CGMutablePathRef framePath = CGPathCreateMutable();
        CGPathAddRect(framePath, NULL, CGRectMake(54, 64, 504, 668));
        CTFrameRef frame = CTFramesetterCreateFrame(
            framesetter, CFRangeMake(location, 0), framePath, NULL);
        CTFrameDraw(frame, context);
        CFRange visible = CTFrameGetVisibleStringRange(frame);
        location += visible.length;

        CFRelease(frame);
        CGPathRelease(framePath);
        CGContextRestoreGState(context);
        CGPDFContextEndPage(context);
        pageNumber++;

        if (visible.length == 0 && totalLength > 0) break;
    } while (location < totalLength || (totalLength == 0 && pageNumber == 2));

    CFRelease(framesetter);
    CGPDFContextClose(context);
    CGContextRelease(context);
    return YES;
}

static NSString *ASCIIText(NSString *value) {
    if (!value) return @"";
    NSMutableString *s = [value mutableCopy];
    NSDictionary *replacements = @{
        @"\u2018": @"'", @"\u2019": @"'", @"\u201c": @"\"", @"\u201d": @"\"",
        @"\u2013": @"-", @"\u2014": @"-", @"\u2011": @"-", @"\u00a0": @" ",
        @"\r\n": @"\n", @"\r": @"\n"
    };
    for (NSString *key in replacements) {
        [s replaceOccurrencesOfString:key withString:replacements[key]
                              options:0 range:NSMakeRange(0, s.length)];
    }
    return s;
}

static NSString *RegexReplace(NSString *input, NSString *pattern, NSString *replacement) {
    NSError *error = nil;
    NSRegularExpression *regex = [NSRegularExpression regularExpressionWithPattern:pattern
                                                                           options:NSRegularExpressionDotMatchesLineSeparators
                                                                             error:&error];
    if (!regex || error) return input;
    return [regex stringByReplacingMatchesInString:input options:0
                                             range:NSMakeRange(0, input.length)
                                      withTemplate:replacement];
}

static NSString *CleanBody(NSString *body) {
    NSString *s = ASCIIText(body ?: @"");
    s = RegexReplace(s, @"!\\[[^\\]]*\\]\\([^\\)]*\\)", @"");
    s = RegexReplace(s, @"\\[([^\\]]+)\\]\\([^\\)]*\\)", @"$1");
    s = RegexReplace(s, @"<[^>]+>", @"");
    s = [s stringByReplacingOccurrencesOfString:@"**" withString:@""];
    s = [s stringByReplacingOccurrencesOfString:@"__" withString:@""];
    s = [s stringByReplacingOccurrencesOfString:@"&nbsp;" withString:@" "];
    s = [s stringByReplacingOccurrencesOfString:@"&amp;" withString:@"&"];
    s = RegexReplace(s, @"[ \\t]+\\n", @"\n");
    s = RegexReplace(s, @"\\n{3,}", @"\n\n");
    return [s stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
}

static NSString *NewTextOnly(NSString *body) {
    NSString *s = CleanBody(body);
    NSArray<NSString *> *markers = @[@"\n* * *\n", @"\n________________________________\n", @"\nFrom:", @"\n**From:**"];
    NSUInteger cut = NSNotFound;
    for (NSString *marker in markers) {
        NSRange range = [s rangeOfString:marker options:NSCaseInsensitiveSearch];
        if (range.location != NSNotFound && range.location > 20 &&
            (cut == NSNotFound || range.location < cut)) {
            cut = range.location;
        }
    }
    if (cut != NSNotFound) s = [s substringToIndex:cut];
    return [s stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
}

static NSString *DictionaryAddress(id object) {
    if ([object isKindOfClass:NSString.class]) return object;
    if (![object isKindOfClass:NSDictionary.class]) return @"";
    NSDictionary *d = object;
    NSDictionary *email = d[@"emailAddress"];
    if ([email isKindOfClass:NSDictionary.class]) {
        NSString *name = email[@"name"] ?: @"";
        NSString *address = email[@"address"] ?: @"";
        if (name.length && address.length) return [NSString stringWithFormat:@"%@ <%@>", name, address];
        return address.length ? address : name;
    }
    return d[@"address"] ?: d[@"name"] ?: @"";
}

static NSString *SenderForMessage(NSDictionary *message) {
    id direct = message[@"from"];
    if ([direct isKindOfClass:NSString.class] && [direct length]) return direct;
    NSString *sender = DictionaryAddress(message[@"from_recipient"]);
    if (!sender.length) sender = DictionaryAddress(message[@"sender"]);
    return sender.length ? sender : @"Unknown sender";
}

static NSString *RecipientsForMessage(NSDictionary *message) {
    id direct = message[@"to"];
    NSMutableArray *parts = [NSMutableArray array];
    if ([direct isKindOfClass:NSArray.class]) {
        for (id item in direct) {
            NSString *value = DictionaryAddress(item);
            if (value.length) [parts addObject:value];
        }
    }
    id nested = message[@"toRecipients"];
    if ([nested isKindOfClass:NSArray.class]) {
        for (id item in nested) {
            NSString *value = DictionaryAddress(item);
            if (value.length) [parts addObject:value];
        }
    }
    return parts.count ? [parts componentsJoinedByString:@"; "] : @"Not captured";
}

static NSString *RawBody(NSDictionary *message) {
    id body = message[@"body"];
    if ([body isKindOfClass:NSString.class]) return body;
    if ([body isKindOfClass:NSDictionary.class]) {
        NSString *content = body[@"content"];
        if ([content isKindOfClass:NSString.class]) return content;
    }
    NSString *preview = message[@"bodyPreview"];
    return [preview isKindOfClass:NSString.class] ? preview : @"";
}

static void CollectMessageDictionaries(id object, NSMutableArray<NSDictionary *> *result) {
    if ([object isKindOfClass:NSDictionary.class]) {
        NSDictionary *d = object;
        if ([d[@"subject"] isKindOfClass:NSString.class] &&
            (d[@"body"] || d[@"bodyPreview"])) {
            [result addObject:d];
        }
        for (id value in d.allValues) CollectMessageDictionaries(value, result);
    } else if ([object isKindOfClass:NSArray.class]) {
        for (id value in object) CollectMessageDictionaries(value, result);
    }
}

static BOOL MessageIsRelevant(NSDictionary *message) {
    NSString *subject = [message[@"subject"] lowercaseString] ?: @"";
    NSString *body = [RawBody(message) lowercaseString];
    if ([subject containsString:@"onesta payment claim"] ||
        [subject containsString:@"lien on the property"]) return YES;
    NSArray *phrases = @[
        @"per documents provided all subs are paid",
        @"revised invoice to apply the $1000",
        @"please do not make any payment yet",
        @"we have a hold on app. $51k",
        @"authorize payment of $40,000",
        @"setup a call with troy",
        @"set up a call with troy"
    ];
    for (NSString *phrase in phrases) if ([body containsString:phrase]) return YES;
    return NO;
}

static NSArray<NSDictionary *> *LoadEmailChronology(NSArray<NSString *> *archivePaths,
                                                     NSMutableArray<NSDictionary *> *provenance) {
    NSMutableDictionary<NSString *, NSDictionary *> *dedup = [NSMutableDictionary dictionary];
    NSFileManager *fm = NSFileManager.defaultManager;
    for (NSString *relative in archivePaths) {
        NSString *path = [Workspace stringByAppendingPathComponent:relative];
        NSData *data = [NSData dataWithContentsOfFile:path];
        if (!data) continue;
        NSError *error = nil;
        id json = [NSJSONSerialization JSONObjectWithData:data options:0 error:&error];
        if (!json || error) continue;
        NSMutableArray<NSDictionary *> *messages = [NSMutableArray array];
        CollectMessageDictionaries(json, messages);
        NSMutableArray *includedIds = [NSMutableArray array];
        for (NSDictionary *message in messages) {
            if (!MessageIsRelevant(message)) continue;
            NSString *date = message[@"sentDateTime"] ?: message[@"receivedDateTime"] ?: message[@"date_local"] ?: @"";
            NSString *key = message[@"internetMessageId"] ?: message[@"id"] ?: message[@"record_id"];
            if (!key.length) {
                key = [NSString stringWithFormat:@"%@|%@|%@", date,
                       message[@"subject"] ?: @"", SenderForMessage(message)];
            }
            NSMutableDictionary *copy = [message mutableCopy];
            copy[@"_source_archive"] = relative;
            NSDictionary *existing = dedup[key];
            if (!existing || RawBody(copy).length > RawBody(existing).length) dedup[key] = copy;
            [includedIds addObject:key];
        }
        [provenance addObject:@{
            @"path": relative,
            @"sha256": @"PENDING",
            @"included_message_keys": includedIds
        }];
        (void)fm;
    }
    NSArray *values = dedup.allValues;
    return [values sortedArrayUsingComparator:^NSComparisonResult(NSDictionary *a, NSDictionary *b) {
        NSString *da = a[@"sentDateTime"] ?: a[@"receivedDateTime"] ?: a[@"date_local"] ?: @"";
        NSString *db = b[@"sentDateTime"] ?: b[@"receivedDateTime"] ?: b[@"date_local"] ?: @"";
        return [da compare:db];
    }];
}

static NSString *PacificDate(NSString *iso) {
    if (!iso.length) return @"Date not captured";
    NSISO8601DateFormatter *isoFormatter = [[NSISO8601DateFormatter alloc] init];
    NSDate *date = [isoFormatter dateFromString:iso];
    if (!date) return ASCIIText(iso);
    NSDateFormatter *formatter = [[NSDateFormatter alloc] init];
    formatter.locale = [NSLocale localeWithLocaleIdentifier:@"en_US_POSIX"];
    formatter.timeZone = [NSTimeZone timeZoneWithName:@"America/Los_Angeles"];
    formatter.dateFormat = @"MMM d, yyyy h:mm a 'PT'";
    return [formatter stringFromDate:date];
}

static NSMutableAttributedString *FrontMatter(void) {
    NSMutableAttributedString *s = [[NSMutableAttributedString alloc] init];
    Append(s, @"iSMASH EVERETT\n", 25, YES, Navy(), 1, 0);
    Append(s, @"LIEN AND DISBURSEMENT EVIDENCE PACKET\n", 18, YES, Navy(), 1, 16);
    Append(s, @"Prepared December 12, 2026\n607 SE Everett Mall Way, Suite 1, Everett, Washington\n\n", 11, NO, Muted(), 2, 10);
    Append(s, @"Purpose\n", 14, YES, Navy(), 2, 4);
    Append(s, @"Focused source packet for the proposed $40,000 Carney partial disbursement and the reported Onesta lien filing. This packet is factual and does not admit that any claimed balance or lien is valid.\n\n", 10.5, NO, NSColor.blackColor, 3, 6);
    Append(s, @"Current evidence status\n", 14, YES, Navy(), 2, 4);
    Append(s, @"- Onesta reportedly told Bharath Mysore by telephone that Carney owes approximately $30,000 and that Onesta intends to file a construction lien Monday, December 14. This is a contemporaneous owner report, not a written Onesta claim.\n- No recorded Claim of Lien, recording number, written Onesta invoice ledger, or proof of service is included because none was located in the current records.\n- Carney states that Onesta's unconditional waiver covers the total Carney-Onesta contract value, that no approved open Onesta change orders exist, and that Carney's requested $40,000 is unrelated to Onesta.\n- Carney separately stated that it will file liens if it is not paid.\n- Quaint Oak stated that approximately $51,000 was being held and later asked whether Bharath wanted to authorize $40,000. No evidence of a completed $40,000 authorization or disbursement was located through the latest archive included here.\n\n", 10.5, NO, NSColor.blackColor, 3, 6);
    Append(s, @"Financial snapshot from current source records\n", 14, YES, Navy(), 2, 4);
    Append(s, @"- Base contract: $459,870.00\n- Approved change orders: $61,156.69\n- Revised contract sum: $521,026.69\n- Carney-recognized prior payments: $469,842.25\n- Corrected Carney claimed balance: $51,184.44\n- Proposed Carney partial payment: $40,000.00\n- Reported Onesta claim: approximately $30,000.00, disputed and unverified\n\n", 10.5, NO, NSColor.blackColor, 3, 6);
    Append(s, @"Decision requested for the lender meeting\n", 14, YES, Navy(), 2, 4);
    Append(s, @"Establish a written payment structure that provides exact Carney account credit and protects the affected property through one of these paths: (1) Carney resolves Onesta and provides a recorded release; (2) a verified lender-controlled joint-payee or escrow transaction with matching releases; (3) a qualifying lien bond; or (4) continued hold pending resolution.\n\n", 10.5, NO, NSColor.blackColor, 3, 6);
    Append(s, @"Exhibit index\n", 14, YES, Navy(), 2, 4);
    Append(s, @"A. Signed Carney design-build agreement (full executed copy)\nB. Corrected Carney final invoice, G702 and conditional final waiver ($51,184.44)\nC. Corrected closeout packet, including Onesta waiver at source PDF page 6\nD1-D5. Signed change-order source forms\nE. Substantial Completion Certificate\nF. Warranty Letter\nG. Relevant email chronology with source archive and Outlook message identifiers\nH. Contemporaneous Onesta lien-threat call report\nI. Owner-prepared change-order payment reconciliation\n\n", 10.5, NO, NSColor.blackColor, 3, 6);
    Append(s, @"Important document notes\n", 14, YES, Navy(), 2, 4);
    Append(s, @"- The $52,184.44 invoice and Carney waiver within Exhibit C were superseded by the $51,184.44 documents in Exhibit B.\n- Carney's current conditional waiver is for the full $51,184.44 balance, not the proposed $40,000 partial payment.\n- The Onesta source waiver identifies $433,979.97 as paid but does not expressly state current balance zero, no retention, or no later work.\n- Internal legal strategy, draft emails, astrology, insurance and the full lease are intentionally excluded from this shareable packet.\n", 10.5, NO, NSColor.blackColor, 3, 6);
    return s;
}

static NSMutableAttributedString *EmailChronology(NSArray<NSDictionary *> *messages) {
    NSMutableAttributedString *s = [[NSMutableAttributedString alloc] init];
    Append(s, @"EXHIBIT G\nRelevant Email Chronology\n\n", 20, YES, Navy(), 1, 8);
    Append(s, @"Method note: Each entry shows the newly authored message text captured in the local Outlook archive. Quoted prior-thread text is removed to avoid duplication. Source archive filenames and Outlook message identifiers are preserved for verification.\n\n", 9.5, NO, Muted(), 3, 8);
    NSInteger index = 1;
    for (NSDictionary *message in messages) {
        NSString *date = message[@"sentDateTime"] ?: message[@"receivedDateTime"] ?: message[@"date_local"] ?: @"";
        NSString *subject = ASCIIText(message[@"subject"] ?: @"No subject");
        NSString *identifier = message[@"internetMessageId"] ?: message[@"id"] ?: message[@"record_id"] ?: @"Not captured";
        NSString *source = message[@"_source_archive"] ?: @"Unknown archive";
        NSString *body = NewTextOnly(RawBody(message));
        if (!body.length) body = CleanBody(message[@"bodyPreview"] ?: @"No body text captured");

        Append(s, [NSString stringWithFormat:@"%ld. %@\n", (long)index, subject], 12, YES, Navy(), 2, 3);
        Append(s, [NSString stringWithFormat:@"Sent: %@\nFrom: %@\nTo: %@\nSource archive: %@\nMessage ID: %@\n\n",
                   PacificDate(date), ASCIIText(SenderForMessage(message)),
                   ASCIIText(RecipientsForMessage(message)), source, ASCIIText(identifier)],
               8.5, NO, Muted(), 1.5, 4);
        Append(s, [body stringByAppendingString:@"\n\n"], 9.5, NO, NSColor.blackColor, 2.5, 10);
        Append(s, @"________________________________________________________________________________\n\n", 8, NO, [NSColor colorWithCalibratedWhite:0.75 alpha:1], 0, 4);
        index++;
    }
    return s;
}

static NSMutableAttributedString *TextExhibit(NSString *title, NSString *subtitle, NSString *text) {
    NSMutableAttributedString *s = [[NSMutableAttributedString alloc] init];
    Append(s, [NSString stringWithFormat:@"%@\n%@\n\n", title, subtitle], 18, YES, Navy(), 1, 10);
    Append(s, [ASCIIText(text) stringByAppendingString:@"\n"], 9.7, NO, NSColor.blackColor, 2.5, 6);
    return s;
}

static NSMutableAttributedString *SectionCover(NSString *label, NSString *title, NSString *note) {
    NSMutableAttributedString *s = [[NSMutableAttributedString alloc] init];
    Append(s, @"\n\n\n\n\n\n", 12, NO, NSColor.blackColor, 0, 0);
    Append(s, [label stringByAppendingString:@"\n"], 16, YES, Navy(), 1, 10);
    Append(s, [title stringByAppendingString:@"\n\n"], 23, YES, Navy(), 1, 14);
    if (note.length) Append(s, [note stringByAppendingString:@"\n"], 11, NO, Muted(), 3, 6);
    return s;
}

static NSString *SHA256ForFile(NSString *path) {
    NSFileHandle *handle = [NSFileHandle fileHandleForReadingAtPath:path];
    if (!handle) return @"";
    CC_SHA256_CTX context;
    CC_SHA256_Init(&context);
    while (true) {
        @autoreleasepool {
            NSData *data = [handle readDataOfLength:1024 * 1024];
            if (data.length == 0) break;
            CC_SHA256_Update(&context, data.bytes, (CC_LONG)data.length);
        }
    }
    [handle closeFile];
    unsigned char digest[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256_Final(digest, &context);
    NSMutableString *hex = [NSMutableString stringWithCapacity:CC_SHA256_DIGEST_LENGTH * 2];
    for (int i = 0; i < CC_SHA256_DIGEST_LENGTH; i++) [hex appendFormat:@"%02x", digest[i]];
    return hex;
}

static NSInteger PDFPageCount(NSString *path) {
    PDFDocument *doc = [[PDFDocument alloc] initWithURL:[NSURL fileURLWithPath:path]];
    return doc ? doc.pageCount : 0;
}

static BOOL CopyFile(NSString *source, NSString *destination) {
    NSFileManager *fm = NSFileManager.defaultManager;
    [fm createDirectoryAtPath:[destination stringByDeletingLastPathComponent]
  withIntermediateDirectories:YES attributes:nil error:nil];
    if ([fm fileExistsAtPath:destination]) [fm removeItemAtPath:destination error:nil];
    return [fm copyItemAtPath:source toPath:destination error:nil];
}

int main(int argc, const char * argv[]) {
    @autoreleasepool {
        NSFileManager *fm = NSFileManager.defaultManager;
        [fm removeItemAtPath:StageRoot error:nil];
        [fm createDirectoryAtPath:StageRoot withIntermediateDirectories:YES attributes:nil error:nil];
        NSString *tempDir = [StageRoot stringByAppendingPathComponent:@"temp"];
        NSString *bundleDir = [StageRoot stringByAppendingPathComponent:@"iSmash_Everett_Lien_Disbursement_Evidence_Packet_2026-12-12"];
        NSString *sourceDir = [bundleDir stringByAppendingPathComponent:@"source_files"];
        [fm createDirectoryAtPath:tempDir withIntermediateDirectories:YES attributes:nil error:nil];
        [fm createDirectoryAtPath:sourceDir withIntermediateDirectories:YES attributes:nil error:nil];

        NSArray<NSString *> *emailArchives = @[
            @"ismash/evidence/emails/2026-11-17_evening_refresh.json",
            @"ismash/evidence/emails/2026-11-30_refresh.json",
            @"ismash/evidence/emails/2026-12-03_1610_refresh.json",
            @"ismash/evidence/emails/2026-12-08_0826_refresh.json",
            @"ismash/evidence/emails/2026-12-11_0928_refresh.json",
            @"ismash/evidence/emails/2026-12-11_1017_refresh.json",
            @"ismash/evidence/emails/2026-12-11_1028_refresh.json",
            @"ismash/evidence/emails/2026-12-11_1055_refresh.json",
            @"ismash/evidence/emails/2026-12-11_1108_refresh.json",
            @"ismash/evidence/emails/2026-12-11_1223_refresh.json",
            @"ismash/evidence/emails/2026-12-11_1256_refresh.json"
        ];

        NSMutableArray<NSDictionary *> *emailProvenance = [NSMutableArray array];
        NSArray<NSDictionary *> *messages = LoadEmailChronology(emailArchives, emailProvenance);

        NSMutableArray<NSDictionary *> *selectedEmailRecords = [NSMutableArray array];
        for (NSDictionary *message in messages) {
            NSString *date = message[@"sentDateTime"] ?: message[@"receivedDateTime"] ?: message[@"date_local"] ?: @"";
            NSString *identifier = message[@"internetMessageId"] ?: message[@"id"] ?: message[@"record_id"] ?: @"";
            NSString *newText = NewTextOnly(RawBody(message));
            if (!newText.length) newText = CleanBody(message[@"bodyPreview"] ?: @"");
            [selectedEmailRecords addObject:@{
                @"date":date,
                @"subject":message[@"subject"] ?: @"",
                @"from":SenderForMessage(message),
                @"to":RecipientsForMessage(message),
                @"message_id":identifier,
                @"source_archive":message[@"_source_archive"] ?: @"",
                @"newly_authored_message_text":newText
            }];
        }

        NSString *selectedEmailRecordsPath = [sourceDir stringByAppendingPathComponent:
                                              @"06_communications/Selected_Email_Records.json"];
        [fm createDirectoryAtPath:[selectedEmailRecordsPath stringByDeletingLastPathComponent]
      withIntermediateDirectories:YES attributes:nil error:nil];
        NSData *selectedEmailData = [NSJSONSerialization dataWithJSONObject:selectedEmailRecords
                                                                     options:NSJSONWritingPrettyPrinted | NSJSONWritingSortedKeys
                                                                       error:nil];
        [selectedEmailData writeToFile:selectedEmailRecordsPath atomically:YES];

        NSString *frontPDF = [tempDir stringByAppendingPathComponent:@"00_front_matter.pdf"];
        NSString *emailPDF = [sourceDir stringByAppendingPathComponent:@"06_communications/Exhibit_G_Email_Chronology.pdf"];
        NSString *callPDF = [sourceDir stringByAppendingPathComponent:@"07_call_notes/Exhibit_H_Onesta_Call_Report.pdf"];
        NSString *reconPDF = [sourceDir stringByAppendingPathComponent:@"08_accounting/Exhibit_I_Change_Order_Reconciliation.pdf"];
        [fm createDirectoryAtPath:[emailPDF stringByDeletingLastPathComponent] withIntermediateDirectories:YES attributes:nil error:nil];
        [fm createDirectoryAtPath:[callPDF stringByDeletingLastPathComponent] withIntermediateDirectories:YES attributes:nil error:nil];
        [fm createDirectoryAtPath:[reconPDF stringByDeletingLastPathComponent] withIntermediateDirectories:YES attributes:nil error:nil];

        WriteAttributedPDF(FrontMatter(), frontPDF, @"iSmash Everett - lien and disbursement evidence packet");
        WriteAttributedPDF(EmailChronology(messages), emailPDF, @"Exhibit G - relevant email chronology");

        NSString *callPath = [Workspace stringByAppendingPathComponent:@"ismash/evidence/calls/2026-12-11_onesta_lien_call_report.txt"];
        NSString *callText = [NSString stringWithContentsOfFile:callPath encoding:NSUTF8StringEncoding error:nil] ?: @"";
        NSString *bundledCallText = [sourceDir stringByAppendingPathComponent:
                                     @"07_call_notes/2026-12-11_onesta_lien_call_report.txt"];
        CopyFile(callPath, bundledCallText);
        WriteAttributedPDF(TextExhibit(@"EXHIBIT H", @"Contemporaneous Onesta Lien-Threat Call Report", callText),
                           callPDF, @"Exhibit H - contemporaneous call report");

        NSString *reconPath = [Workspace stringByAppendingPathComponent:@"ismash/evidence/payments/2026-11-18/change_order_payment_reconciliation.txt"];
        NSString *reconText = [NSString stringWithContentsOfFile:reconPath encoding:NSUTF8StringEncoding error:nil] ?: @"";
        NSString *bundledReconText = [sourceDir stringByAppendingPathComponent:
                                      @"08_accounting/change_order_payment_reconciliation.txt"];
        CopyFile(reconPath, bundledReconText);
        WriteAttributedPDF(TextExhibit(@"EXHIBIT I", @"Owner-Prepared Change-Order Payment Reconciliation", reconText),
                           reconPDF, @"Exhibit I - owner-prepared reconciliation");

        NSArray<NSDictionary *> *sourceSpecs = @[
            @{@"label":@"A", @"title":@"Signed Carney Design-Build Agreement",
              @"note":@"Full executed agreement. Relevant payment, subcontractor and final-payment provisions appear within the source document.",
              @"source":@"ismash/evidence/contracts/2026-01-19_signed_carney_agreement.pdf",
              @"bundle":@"01_contract/Exhibit_A_Signed_Carney_Agreement.pdf"},
            @{@"label":@"B", @"title":@"Corrected Final Invoice, G702 and Carney Conditional Final Waiver",
              @"note":@"Corrected claimed balance: $51,184.44. This supersedes the $52,184.44 invoice contained in Exhibit C.",
              @"source":@"ismash/evidence/contracts/attachments/2026-12-03/CCS Invoice #5 iSmash Seattle $51,184.44 R.pdf",
              @"bundle":@"02_accounting/Exhibit_B_Revised_Final_Invoice_51184.44.pdf"},
            @{@"label":@"C", @"title":@"Corrected Carney Closeout Packet and Lien Waivers",
              @"note":@"Includes Carney's superseded $52,184.44 invoice/waiver and the signed/notarized Onesta waiver showing $433,979.97 paid at source PDF page 6.",
              @"source":@"ismash/evidence/emails/attachments/2026-11-17/iSMASH_Everett_Closeout_Revised_Final.pdf",
              @"bundle":@"03_closeout/Exhibit_C_Corrected_Closeout_Packet.pdf"},
            @{@"label":@"D1", @"title":@"Signed Change Orders 1-4",
              @"note":@"Source forms for the first four approved change orders.",
              @"source":@"ismash/evidence/payments/2026-11-18/COs_1-4_signed_source.pdf",
              @"bundle":@"04_change_orders/Exhibit_D1_COs_1-4_Signed.pdf"},
            @{@"label":@"D2", @"title":@"Signed Change Order 5 - Structural Steel",
              @"note":@"Signed source form, value $9,175.00.",
              @"source":@"ismash/evidence/payments/2026-11-18/CO5_structural_steel_signed.pdf",
              @"bundle":@"04_change_orders/Exhibit_D2_CO5_Signed.pdf"},
            @{@"label":@"D3", @"title":@"Signed Revised Change Order 6 - Drilling",
              @"note":@"Signed revised source form, value $8,700.00.",
              @"source":@"ismash/evidence/payments/2026-11-18/CO6_revised_drilling_signed.pdf",
              @"bundle":@"04_change_orders/Exhibit_D3_CO6_Revised_Signed.pdf"},
            @{@"label":@"D4", @"title":@"Signed Change Orders 7-9 - Permit Items",
              @"note":@"Signed source forms for HVAC, electrical and plumbing permit items.",
              @"source":@"ismash/evidence/payments/2026-11-18/COs_7-9_permits_signed.pdf",
              @"bundle":@"04_change_orders/Exhibit_D4_COs_7-9_Signed.pdf"},
            @{@"label":@"D5", @"title":@"Latest Corrected Change Order",
              @"note":@"Latest corrected source form, value $3,356.40.",
              @"source":@"ismash/evidence/contracts/Carney_Contracting_CO-iSmash-0017_Corrected.pdf",
              @"bundle":@"04_change_orders/Exhibit_D5_Latest_CO_Corrected.pdf"},
            @{@"label":@"E", @"title":@"Substantial Completion Certificate",
              @"note":@"Contractor-issued closeout document; inclusion does not establish owner acceptance of all work.",
              @"source":@"ismash/evidence/contracts/Substantial Completion Certificate 11.18.2026.pdf",
              @"bundle":@"05_closeout/Exhibit_E_Substantial_Completion_Certificate.pdf"},
            @{@"label":@"F", @"title":@"Warranty Letter",
              @"note":@"Contractor-issued closeout document.",
              @"source":@"ismash/evidence/contracts/Warranty Letter 11.18.2026.pdf",
              @"bundle":@"05_closeout/Exhibit_F_Warranty_Letter.pdf"}
        ];

        NSMutableArray<NSDictionary *> *sections = [NSMutableArray array];
        NSMutableArray<NSDictionary *> *manifestFiles = [NSMutableArray array];
        for (NSDictionary *spec in sourceSpecs) {
            NSString *sourcePath = [Workspace stringByAppendingPathComponent:spec[@"source"]];
            NSString *bundlePath = [sourceDir stringByAppendingPathComponent:spec[@"bundle"]];
            if (!CopyFile(sourcePath, bundlePath)) {
                fprintf(stderr, "Failed to copy %s\n", sourcePath.UTF8String);
                return 2;
            }
            NSMutableDictionary *entry = [spec mutableCopy];
            entry[@"path"] = bundlePath;
            [sections addObject:entry];
            [manifestFiles addObject:@{
                @"exhibit": spec[@"label"],
                @"title": spec[@"title"],
                @"original_path": sourcePath,
                @"bundled_path": [@"source_files" stringByAppendingPathComponent:spec[@"bundle"]],
                @"sha256_original": SHA256ForFile(sourcePath),
                @"sha256_bundled": SHA256ForFile(bundlePath),
                @"pages": @(PDFPageCount(bundlePath))
            }];
        }

        [sections addObject:@{@"label":@"G", @"title":@"Relevant Email Chronology",
                              @"note":@"Filtered chronology with message identifiers and source archive provenance.",
                              @"path":emailPDF}];
        [sections addObject:@{@"label":@"H", @"title":@"Contemporaneous Onesta Call Report",
                              @"note":@"Owner-reported telephone statements; not independent written Onesta evidence.",
                              @"path":callPDF}];
        [sections addObject:@{@"label":@"I", @"title":@"Change-Order Payment Reconciliation",
                              @"note":@"Owner-prepared working reconciliation; source forms are Exhibits D1-D5.",
                              @"path":reconPDF}];

        for (NSDictionary *generated in @[
            @{@"exhibit":@"G", @"title":@"Relevant Email Chronology", @"path":emailPDF},
            @{@"exhibit":@"H", @"title":@"Contemporaneous Onesta Call Report", @"path":callPDF},
            @{@"exhibit":@"I", @"title":@"Change-Order Payment Reconciliation", @"path":reconPDF}
        ]) {
            NSString *relative = [generated[@"path"] substringFromIndex:bundleDir.length + 1];
            [manifestFiles addObject:@{
                @"exhibit":generated[@"exhibit"], @"title":generated[@"title"],
                @"generated_from_current_records":@YES,
                @"bundled_path":relative,
                @"sha256_bundled":SHA256ForFile(generated[@"path"]),
                @"pages":@(PDFPageCount(generated[@"path"]))
            }];
        }

        [manifestFiles addObject:@{
            @"exhibit":@"G", @"title":@"Selected Email Records (machine-readable)",
            @"generated_from_current_records":@YES,
            @"bundled_path":@"source_files/06_communications/Selected_Email_Records.json",
            @"sha256_bundled":SHA256ForFile(selectedEmailRecordsPath),
            @"record_count":@(selectedEmailRecords.count),
            @"content_scope":@"Metadata and newly authored text only; quoted reply chains excluded"
        }];
        [manifestFiles addObject:@{
            @"exhibit":@"H", @"title":@"Underlying Onesta Call Report Text",
            @"original_path":callPath,
            @"bundled_path":@"source_files/07_call_notes/2026-12-11_onesta_lien_call_report.txt",
            @"sha256_original":SHA256ForFile(callPath),
            @"sha256_bundled":SHA256ForFile(bundledCallText)
        }];
        [manifestFiles addObject:@{
            @"exhibit":@"I", @"title":@"Underlying Change-Order Reconciliation Text",
            @"original_path":reconPath,
            @"bundled_path":@"source_files/08_accounting/change_order_payment_reconciliation.txt",
            @"sha256_original":SHA256ForFile(reconPath),
            @"sha256_bundled":SHA256ForFile(bundledReconText)
        }];

        PDFDocument *combined = [[PDFDocument alloc] init];
        NSMutableArray<NSDictionary *> *pageMap = [NSMutableArray array];
        PDFOutline *root = [[PDFOutline alloc] init];

        PDFDocument *frontDoc = [[PDFDocument alloc] initWithURL:[NSURL fileURLWithPath:frontPDF]];
        for (NSInteger i = 0; i < frontDoc.pageCount; i++) {
            [combined insertPage:[frontDoc pageAtIndex:i] atIndex:combined.pageCount];
        }
        if (combined.pageCount) {
            PDFOutline *frontOutline = [[PDFOutline alloc] init];
            frontOutline.label = @"Packet summary and exhibit index";
            frontOutline.destination = [[PDFDestination alloc] initWithPage:[combined pageAtIndex:0]
                                                                    atPoint:CGPointMake(0, 792)];
            [root insertChild:frontOutline atIndex:root.numberOfChildren];
        }

        for (NSDictionary *section in sections) {
            NSString *label = section[@"label"];
            NSString *title = section[@"title"];
            NSString *note = section[@"note"] ?: @"";
            NSString *sourcePath = section[@"path"];
            if (!sourcePath.length) continue;

            NSString *separator = [tempDir stringByAppendingPathComponent:
                                   [NSString stringWithFormat:@"separator_%@.pdf", label]];
            WriteAttributedPDF(SectionCover([NSString stringWithFormat:@"EXHIBIT %@", label], title, note),
                               separator, [NSString stringWithFormat:@"Exhibit %@ - %@", label, title]);
            NSInteger start = combined.pageCount + 1;
            PDFDocument *separatorDoc = [[PDFDocument alloc] initWithURL:[NSURL fileURLWithPath:separator]];
            for (NSInteger i = 0; i < separatorDoc.pageCount; i++) {
                [combined insertPage:[separatorDoc pageAtIndex:i] atIndex:combined.pageCount];
            }
            PDFDocument *sourceDoc = [[PDFDocument alloc] initWithURL:[NSURL fileURLWithPath:sourcePath]];
            for (NSInteger i = 0; i < sourceDoc.pageCount; i++) {
                [combined insertPage:[sourceDoc pageAtIndex:i] atIndex:combined.pageCount];
            }
            NSInteger end = combined.pageCount;
            [pageMap addObject:@{@"exhibit":label, @"title":title,
                                 @"packet_start_page":@(start), @"packet_end_page":@(end),
                                 @"source_pages":@(sourceDoc.pageCount)}];

            PDFOutline *item = [[PDFOutline alloc] init];
            item.label = [NSString stringWithFormat:@"Exhibit %@ - %@", label, title];
            item.destination = [[PDFDestination alloc] initWithPage:[combined pageAtIndex:start - 1]
                                                            atPoint:CGPointMake(0, 792)];
            [root insertChild:item atIndex:root.numberOfChildren];
        }
        combined.outlineRoot = root;
        combined.documentAttributes = @{
            PDFDocumentTitleAttribute:@"iSmash Everett Lien and Disbursement Evidence Packet",
            PDFDocumentAuthorAttribute:@"Smash District LLC",
            PDFDocumentSubjectAttribute:@"Carney / Onesta lien and proposed $40,000 disbursement"
        };

        NSString *combinedPDF = [bundleDir stringByAppendingPathComponent:@"iSmash_Everett_Lien_Disbursement_Evidence_Packet_2026-12-12.pdf"];
        if (![combined writeToURL:[NSURL fileURLWithPath:combinedPDF]]) {
            fprintf(stderr, "Failed to write combined PDF\n");
            return 3;
        }

        NSMutableArray *resolvedProvenance = [NSMutableArray array];
        for (NSDictionary *entry in emailProvenance) {
            NSMutableDictionary *copy = [entry mutableCopy];
            NSString *sourcePath = [Workspace stringByAppendingPathComponent:entry[@"path"]];
            copy[@"sha256"] = SHA256ForFile(sourcePath);
            [resolvedProvenance addObject:copy];
        }

        NSDictionary *manifest = @{
            @"packet_title":@"iSmash Everett Lien and Disbursement Evidence Packet",
            @"prepared_date":@"2026-12-12",
            @"evidence_cutoff":@"2026-12-11 12:56 PM PT",
            @"combined_pdf_sha256":SHA256ForFile(combinedPDF),
            @"combined_pdf_pages":@(PDFPageCount(combinedPDF)),
            @"original_source_files":manifestFiles,
            @"email_archive_provenance":resolvedProvenance,
            @"page_map":pageMap,
            @"limitations":@[
                @"No recorded Onesta lien, recording number, written Onesta invoice ledger or proof of service was located in the current records.",
                @"Telephone statements are expressly labeled owner-reported and unverified.",
                @"Draft emails, legal strategy notes, astrology, insurance and the full lease are excluded from the shareable packet.",
                @"The source PDFs are copied byte-for-byte; generated chronology and summary exhibits are identified as generated.",
                @"The selected-email JSON contains metadata and newly authored message text only; quoted reply chains and unrelated mailbox content are excluded."
            ]
        };
        NSData *manifestData = [NSJSONSerialization dataWithJSONObject:manifest
                                                               options:NSJSONWritingPrettyPrinted | NSJSONWritingSortedKeys
                                                                 error:nil];
        [manifestData writeToFile:[bundleDir stringByAppendingPathComponent:@"00_SOURCE_MANIFEST.json"] atomically:YES];

        NSMutableString *readme = [NSMutableString string];
        [readme appendString:@"iSMASH EVERETT - LIEN AND DISBURSEMENT EVIDENCE PACKET\n"];
        [readme appendString:@"Prepared December 12, 2026\n\n"];
        [readme appendString:@"Primary deliverable:\n- iSmash_Everett_Lien_Disbursement_Evidence_Packet_2026-12-12.pdf\n\n"];
        [readme appendString:@"This is a focused, shareable packet for the Quaint Oak / Carney meeting. It contains original source PDFs plus generated communication and reconciliation exhibits. No recorded Onesta lien was available at the evidence cutoff.\n\n"];
        [readme appendString:@"The source manifest records original paths, hashes, bundled-copy hashes, email archive hashes and combined-PDF page ranges. The selected-email JSON contains metadata and newly authored text only; quoted reply chains are excluded. Draft emails and internal strategy notes are excluded.\n"];
        [readme writeToFile:[bundleDir stringByAppendingPathComponent:@"00_README.txt"]
                  atomically:YES encoding:NSUTF8StringEncoding error:nil];

        printf("PACKET_DIR=%s\n", bundleDir.UTF8String);
        printf("COMBINED_PDF=%s\n", combinedPDF.UTF8String);
        printf("PAGES=%ld\n", (long)PDFPageCount(combinedPDF));
        printf("MESSAGES=%ld\n", (long)messages.count);
        for (NSDictionary *range in pageMap) {
            printf("EXHIBIT_%s=%s-%s\n", [range[@"exhibit"] UTF8String],
                   [[range[@"packet_start_page"] stringValue] UTF8String],
                   [[range[@"packet_end_page"] stringValue] UTF8String]);
        }
    }
    return 0;
}
