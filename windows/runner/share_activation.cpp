#include "share_activation.h"

#include <windows.h>
#include <unknwn.h>

#include <winrt/base.h>
#include <winrt/Windows.ApplicationModel.Activation.h>
#include <winrt/Windows.ApplicationModel.DataTransfer.ShareTarget.h>
#include <winrt/Windows.ApplicationModel.DataTransfer.h>
#include <winrt/Windows.ApplicationModel.h>
#include <winrt/Windows.Foundation.Collections.h>
#include <winrt/Windows.Foundation.h>
#include <winrt/Windows.Storage.h>

#include <fstream>
#include <string>
#include <thread>
#include <vector>

#include "utils.h"

namespace {

namespace activation = winrt::Windows::ApplicationModel::Activation;
namespace transfer = winrt::Windows::ApplicationModel::DataTransfer;
namespace storage = winrt::Windows::Storage;

// At most this many files and characters of text from one share.
constexpr size_t kMaxFiles = 100;
constexpr size_t kMaxText = 65536;

// A JSON string literal for `value`.
std::string Json(const std::wstring& value) {
  const std::string utf8 = Utf8FromUtf16(value.c_str());
  std::string out = "\"";
  for (unsigned char c : utf8) {
    switch (c) {
      case '"':
        out += "\\\"";
        break;
      case '\\':
        out += "\\\\";
        break;
      default:
        if (c < 0x20) {
          char escaped[8];
          snprintf(escaped, sizeof(escaped), "\\u%04x", c);
          out += escaped;
        } else {
          out += static_cast<char>(c);
        }
    }
  }
  return out + "\"";
}

std::wstring TempFolder() {
  wchar_t buffer[MAX_PATH + 1];
  const DWORD length = ::GetTempPathW(MAX_PATH + 1, buffer);
  return std::wstring(buffer, length);
}

std::wstring Read() {
  const auto args = winrt::Windows::ApplicationModel::AppInstance::
      GetActivatedEventArgs();
  if (!args || args.Kind() != activation::ActivationKind::ShareTarget) {
    return L"";
  }
  const auto share =
      args.as<activation::ShareTargetActivatedEventArgs>().ShareOperation();
  const auto data = share.Data();
  share.ReportStarted();

  const std::wstring stamp = std::to_wstring(::GetTickCount64());
  const std::wstring temp = TempFolder();
  const std::wstring copies = temp + L"AirChat-share-" + stamp;
  bool copied = false;

  std::vector<std::wstring> files;
  if (data.Contains(transfer::StandardDataFormats::StorageItems())) {
    for (const auto& item : data.GetStorageItemsAsync().get()) {
      if (files.size() >= kMaxFiles) break;
      const auto file = item.try_as<storage::StorageFile>();
      if (!file) continue;  // Folders aren't sent.
      std::wstring path{file.Path()};
      if (path.empty() ||
          ::GetFileAttributesW(path.c_str()) == INVALID_FILE_ATTRIBUTES) {
        // Not a file on disk (shared from another app): copy it out.
        if (!copied) {
          ::CreateDirectoryW(copies.c_str(), nullptr);
          copied = true;
        }
        const auto folder =
            storage::StorageFolder::GetFolderFromPathAsync(copies).get();
        path = file.CopyAsync(folder, file.Name(),
                              storage::NameCollisionOption::GenerateUniqueName)
                   .get()
                   .Path();
      }
      files.push_back(path);
    }
  }
  std::wstring text;
  if (data.Contains(transfer::StandardDataFormats::Text())) {
    text = data.GetTextAsync().get();
  } else if (data.Contains(transfer::StandardDataFormats::WebLink())) {
    text = data.GetWebLinkAsync().get().AbsoluteUri();
  }
  if (text.size() > kMaxText) text.resize(kMaxText);
  share.ReportDataRetrieved();

  std::string json = "{\"files\":[";
  for (size_t i = 0; i < files.size(); ++i) {
    if (i > 0) json += ",";
    json += Json(files[i]);
  }
  json += "]";
  if (!text.empty()) json += ",\"text\":" + Json(text);
  if (copied) json += ",\"dir\":" + Json(copies);
  json += "}";

  const std::wstring json_path = temp + L"AirChat-share-" + stamp + L".json";
  std::ofstream out(json_path, std::ios::binary);
  out << json;
  out.close();
  share.ReportCompleted();
  return out ? json_path : L"";
}

}  // namespace

std::wstring ReadShareActivation() {
  // WinRT's blocking get() isn't allowed on the UI (STA) thread: read on a
  // worker thread in the multithreaded apartment.
  std::wstring result;
  std::thread worker([&result] {
    try {
      winrt::init_apartment(winrt::apartment_type::multi_threaded);
      result = Read();
    } catch (...) {
      // Not packaged, not a share, or the data couldn't be read: start as
      // usual.
      result.clear();
    }
    winrt::uninit_apartment();
  });
  worker.join();
  return result;
}
