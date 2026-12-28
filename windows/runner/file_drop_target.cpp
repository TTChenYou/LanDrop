#include "file_drop_target.h"

#include <shellapi.h>

#include <utility>

#include "utils.h"

namespace {

FORMATETC FileListFormat() {
  return {CF_HDROP, nullptr, DVASPECT_CONTENT, -1, TYMED_HGLOBAL};
}

flutter::EncodableList ReadFileList(IDataObject* data) {
  flutter::EncodableList files;
  FORMATETC format = FileListFormat();
  STGMEDIUM medium = {};
  if (FAILED(data->GetData(&format, &medium))) {
    return files;
  }
  HDROP drop = static_cast<HDROP>(::GlobalLock(medium.hGlobal));
  if (drop) {
    const UINT count = ::DragQueryFileW(drop, 0xFFFFFFFF, nullptr, 0);
    for (UINT index = 0; index < count; ++index) {
      const UINT length = ::DragQueryFileW(drop, index, nullptr, 0);
      std::wstring path(length + 1, L'\0');
      ::DragQueryFileW(drop, index, path.data(), length + 1);
      std::string utf8 = Utf8FromUtf16(path.c_str());
      if (!utf8.empty()) {
        files.emplace_back(std::move(utf8));
      }
    }
    ::GlobalUnlock(medium.hGlobal);
  }
  ::ReleaseStgMedium(&medium);
  return files;
}

}  // namespace

FileDropTarget::FileDropTarget(HWND window, Callback callback)
    : window_(window), callback_(std::move(callback)) {}

FileDropTarget* FileDropTarget::Register(HWND window, Callback callback) {
  auto* target = new FileDropTarget(window, std::move(callback));
  const HRESULT result = ::RegisterDragDrop(window, target);
  // On success OLE holds its own reference until RevokeDragDrop.
  target->Release();
  return SUCCEEDED(result) ? target : nullptr;
}

void FileDropTarget::Unregister() {
  callback_ = nullptr;
  ::RevokeDragDrop(window_);
}

IFACEMETHODIMP FileDropTarget::QueryInterface(REFIID iid, void** object) {
  if (iid == IID_IUnknown || iid == IID_IDropTarget) {
    *object = static_cast<IDropTarget*>(this);
    AddRef();
    return S_OK;
  }
  *object = nullptr;
  return E_NOINTERFACE;
}

IFACEMETHODIMP_(ULONG) FileDropTarget::AddRef() { return ++references_; }

IFACEMETHODIMP_(ULONG) FileDropTarget::Release() {
  const ULONG remaining = --references_;
  if (remaining == 0) {
    delete this;
  }
  return remaining;
}

IFACEMETHODIMP FileDropTarget::DragEnter(IDataObject* data, DWORD, POINTL,
                                         DWORD* effect) {
  FORMATETC format = FileListFormat();
  has_files_ = data->QueryGetData(&format) == S_OK;
  *effect = has_files_ ? DROPEFFECT_COPY : DROPEFFECT_NONE;
  if (has_files_ && callback_) {
    callback_("dragEnter", {});
  }
  return S_OK;
}

IFACEMETHODIMP FileDropTarget::DragOver(DWORD, POINTL, DWORD* effect) {
  *effect = has_files_ ? DROPEFFECT_COPY : DROPEFFECT_NONE;
  return S_OK;
}

IFACEMETHODIMP FileDropTarget::DragLeave() {
  if (has_files_ && callback_) {
    callback_("dragLeave", {});
  }
  has_files_ = false;
  return S_OK;
}

IFACEMETHODIMP FileDropTarget::Drop(IDataObject* data, DWORD, POINTL,
                                    DWORD* effect) {
  *effect = has_files_ ? DROPEFFECT_COPY : DROPEFFECT_NONE;
  if (has_files_ && callback_) {
    callback_("drop", ReadFileList(data));
  }
  has_files_ = false;
  return S_OK;
}
