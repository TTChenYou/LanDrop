#ifndef RUNNER_FILE_DROP_TARGET_H_
#define RUNNER_FILE_DROP_TARGET_H_

#include <flutter/encodable_value.h>
#include <ole2.h>
#include <windows.h>

#include <functional>
#include <string>

// Accepts files dragged from Explorer onto a window.
//
// Reports "dragEnter", "dragLeave" and "drop"; only "drop" carries paths.
class FileDropTarget : public IDropTarget {
 public:
  using Callback =
      std::function<void(const std::string& event, flutter::EncodableList files)>;

  // Returns nullptr when the window cannot be registered. The result is owned
  // by OLE; call Unregister() before the window is destroyed.
  static FileDropTarget* Register(HWND window, Callback callback);
  void Unregister();

  // IUnknown:
  IFACEMETHODIMP QueryInterface(REFIID iid, void** object) override;
  IFACEMETHODIMP_(ULONG) AddRef() override;
  IFACEMETHODIMP_(ULONG) Release() override;

  // IDropTarget:
  IFACEMETHODIMP DragEnter(IDataObject* data, DWORD keys, POINTL point,
                           DWORD* effect) override;
  IFACEMETHODIMP DragOver(DWORD keys, POINTL point, DWORD* effect) override;
  IFACEMETHODIMP DragLeave() override;
  IFACEMETHODIMP Drop(IDataObject* data, DWORD keys, POINTL point,
                      DWORD* effect) override;

 private:
  FileDropTarget(HWND window, Callback callback);
  virtual ~FileDropTarget() = default;

  HWND window_;
  Callback callback_;
  ULONG references_ = 1;
  bool has_files_ = false;
};

#endif  // RUNNER_FILE_DROP_TARGET_H_
