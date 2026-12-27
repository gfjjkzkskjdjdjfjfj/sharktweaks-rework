#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface KRWModelLoadResult : NSObject
@property(nonatomic) BOOL loaded;
@property(nonatomic) BOOL exceptionRaised;
@property(nonatomic) uint64_t programHandle;
@property(nonatomic) uint32_t numInputs;
@property(nonatomic) uint32_t numOutputs;
@property(nonatomic) uint64_t loadDurationNS;
@property(nonatomic, copy) NSString *tag;
@property(nonatomic, copy) NSString *modelFilename;
@property(nonatomic, copy) NSString *errorChain;
@property(nonatomic, strong, nullable) NSError *loadError;
@end

@interface KRWTransport : NSObject

@property(nonatomic, readonly) unsigned int qos;

- (BOOL)startWithError:(NSError **)error;
- (nullable KRWModelLoadResult *)loadModelData:(NSData *)data
                                           tag:(NSString *)tag
                                         error:(NSError **)error;
- (BOOL)acknowledgeObservedLoadResult:(KRWModelLoadResult *)result
                                error:(NSError **)error;
- (void)beginBufferedJournal;
- (void)endBufferedJournal;
- (void)beginBatchedJournal;
- (void)checkpointBatchedJournal;
- (void)endBatchedJournal;
- (void)setStopReadRetriesAfterObservedStore:(BOOL)enabled;
// Evidence-based alternative to the flag above. When a `read-` carrier
// attempt returns a retryable ANE error, the probe is asked whether the
// carrier's store already reached its sink. A YES ends the retry loop: the
// read is complete and another attempt would only replay the malformed
// graph. A NO (or no probe) keeps the bounded retries.
@property(atomic, copy, nullable) BOOL (^readStoreObservedProbe)(void);
// Delay before an unobserved loaded program is unloaded. The default is the
// conservative 1500 ms visibility bound; zero unloads as soon as the load
// returns and is only valid once stores were measured to be synchronous.
- (void)setUnloadDelayMilliseconds:(NSUInteger)milliseconds;
- (NSUInteger)unloadDelayMilliseconds;
- (BOOL)drainPendingUnloadsWithTimeout:(NSTimeInterval)timeout
                                 error:(NSError **)error;

@end

NS_ASSUME_NONNULL_END
