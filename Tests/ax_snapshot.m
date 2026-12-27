#import <AppKit/AppKit.h>
#import <ApplicationServices/ApplicationServices.h>
#import <assert.h>

// Compile this test as its own translation unit. Replace only the three
// external AX calls, leaving the actual snapshot decoder and writer intact.
static NSArray *fixture;
static AXError batchError;
static unsigned batches,reads,writes;
static AXError fakeBatch(AXUIElementRef e,CFArrayRef keys,AXCopyMultipleAttributeOptions options,CFArrayRef *out){
 batches++;
 if(batchError)return batchError;
 *out=(CFArrayRef)CFBridgingRetain(fixture);return kAXErrorSuccess;
}
static AXError fakeSingle(AXUIElementRef e,CFStringRef key,CFTypeRef *out){
 *out=CFBridgingRetain(fixture[reads++]);return kAXErrorSuccess;
}
static AXError fakeSet(AXUIElementRef e,CFStringRef key,CFTypeRef val){
 writes++;return kAXErrorSuccess;
}
#define AXUIElementCopyMultipleAttributeValues fakeBatch
#define AXUIElementCopyAttributeValue fakeSingle
#define AXUIElementSetAttributeValue fakeSet
#import "../Sources/Window/SZWindowManager.m"
#undef AXUIElementCopyMultipleAttributeValues
#undef AXUIElementCopyAttributeValue
#undef AXUIElementSetAttributeValue
int main(void){@autoreleasepool{
 CGPoint p={12,13};CGSize size={322,201};SZRect out;
 id position=CFBridgingRelease(AXValueCreate(kAXValueCGPointType,&p));
 id extent=CFBridgingRelease(AXValueCreate(kAXValueCGSizeType,&size));
 fixture=@[position,extent,@NO,@NO,@"AXWindow",@"AXStandardWindow"];
 assert(readWindow(NULL,SZReadOrdinary,&out)==SZReadOK&&out.x==12&&out.w==322&&batches==1&&reads==0);
 fixture=@[position,extent,@YES,@NO];assert(readWindow(NULL,SZReadState,&out)==SZReadSuspended);
 fixture=@[position,extent,@NO,@YES];assert(readWindow(NULL,SZReadState,&out)==SZReadSuspended);
 fixture=@[position,extent,@NO,@NO,@"AXWindow",@"AXDialog"];assert(readWindow(NULL,SZReadOrdinary,&out)==SZReadSuspended);
 AXError err=kAXErrorAttributeUnsupported;
 fixture=@[position,extent,CFBridgingRelease(AXValueCreate(kAXValueAXErrorType,&err)),NSNull.null];
 assert(readWindow(NULL,SZReadState,&out)==SZReadOK);
 err=kAXErrorCannotComplete;
 fixture=@[position,extent,CFBridgingRelease(AXValueCreate(kAXValueAXErrorType,&err)),@NO];assert(readWindow(NULL,SZReadState,&out)==SZReadSuspended);
 fixture=@[NSNull.null,extent];assert(!frame(NULL,&out));
 fixture=@[position];assert(!frame(NULL,&out));
 fixture=@[position,extent];batchError=kAXErrorCannotComplete;assert(!frame(NULL,&out)&&!reads);
 batchError=kAXErrorNotImplemented;assert(frame(NULL,&out)&&reads==2);
 batchError=0;batches=0;
 SZRect old={12,13,500,500},wanted={12,13,322,201};
 assert(apply(NULL,old,wanted,&out)&&SZRectNear(out,wanted,0)&&writes==1&&batches==1);
 puts("AX batch, invalid attributes, state, timeout, single-read fallback, shrink read-back passed");
}return 0;}
