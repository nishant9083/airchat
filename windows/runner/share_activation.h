#ifndef RUNNER_SHARE_ACTIVATION_H_
#define RUNNER_SHARE_ACTIVATION_H_

#include <string>

// If this process was started by Windows' "Share → AirChat" (an MSIX
// install declares the share target), reads what was shared and writes it
// to a JSON file in the temp folder:
//   {"files": ["C:\\...\\photo.jpg", ...], "text": "...", "dir": "..."}
// `dir` is present when some items had no file on disk and were copied
// into a temp folder (the app deletes it after sending). Returns the JSON
// file's path, or an empty string for a normal start (also when not
// packaged, or on any error). See lib/features/share/share_inbox.dart.
std::wstring ReadShareActivation();

#endif  // RUNNER_SHARE_ACTIVATION_H_
