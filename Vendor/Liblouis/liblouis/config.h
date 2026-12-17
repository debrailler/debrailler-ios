// Darwin configuration for the pinned Liblouis source.
#define PACKAGE_VERSION "3.39.0"
#define WIDECHARS_ARE_UCS4 1

// The caller passes an absolute path into the app's resource bundle.
// Liblouis resolves included tables relative to that file.
#define TABLESDIR ""

// Liblouis uses DEBUG for its internal tracing, including verbose pattern logs.
#undef DEBUG
