#include <stddef.h>
#include <stdint.h>
// macOS libarchive, public C ABI. Read regular members into memory, never extract paths.
struct archive;
struct archive_entry;
struct archive *archive_read_new(void);
int archive_read_support_format_zip(struct archive *);
int archive_read_open_filename(struct archive *, const char *, size_t);
int archive_read_next_header(struct archive *, struct archive_entry **);
const char *archive_entry_pathname(struct archive_entry *);
int64_t archive_entry_size(struct archive_entry *);
long archive_read_data(struct archive *, void *, size_t);
int archive_read_free(struct archive *);

typedef struct { const void *src; size_t size, pos; } ZSTD_inBuffer;
typedef struct { void *dst; size_t size, pos; } ZSTD_outBuffer;
struct ZSTD_DCtx_s;
struct ZSTD_DCtx_s *ZSTD_createDStream(void);
size_t ZSTD_freeDStream(struct ZSTD_DCtx_s *);
size_t ZSTD_initDStream(struct ZSTD_DCtx_s *);
size_t ZSTD_decompressStream(struct ZSTD_DCtx_s *, ZSTD_outBuffer *, ZSTD_inBuffer *);
unsigned ZSTD_isError(size_t);

