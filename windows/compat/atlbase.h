#pragma once

#include <windows.h>
#include <string>

// ATL compatibility stub when Visual Studio C++ ATL component is not installed.
// Provides the CW2A conversion helper used by notification callback activations.
class CW2A {
public:
  explicit CW2A(LPCWSTR psz, UINT nCodePage = CP_ACP) {
    if (!psz) {
      m_str.clear();
      return;
    }
    int len = WideCharToMultiByte(nCodePage, 0, psz, -1, nullptr, 0, nullptr, nullptr);
    if (len > 0) {
      m_str.resize(static_cast<size_t>(len - 1));
      WideCharToMultiByte(nCodePage, 0, psz, -1, &m_str[0], len, nullptr, nullptr);
    }
  }

  operator const char*() const noexcept {
    return m_str.c_str();
  }

  const char* m_psz() const noexcept {
    return m_str.c_str();
  }

private:
  std::string m_str;
};

