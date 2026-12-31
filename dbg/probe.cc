#include <windows.h>
#include <winevt.h>
#include <cstdio>
#pragma comment(lib, "wevtapi.lib")
int main() {
  EVT_HANDLE q = EvtQuery(nullptr, L"Application", L"*[System[Provider[@Name='Application Error'] and EventID=1000]]", EvtQueryChannelPath | EvtQueryReverseDirection);
  printf("query %p err %lu\n", q, GetLastError());
  LPCWSTR a[] = {L"Event/EventData/Data[1]", L"Event/EventData/Data[2]", L"Event/EventData/Data[4]", L"Event/EventData/Data[7]", L"Event/EventData/Data[8]"};
  LPCWSTR b[] = {L"Event/EventData/Data[@Name='AppName']", L"Event/EventData/Data[@Name='AppVersion']", L"Event/EventData/Data[@Name='ModuleName']", L"Event/EventData/Data[@Name='ExceptionCode']", L"Event/EventData/Data[@Name='FaultingOffset']"};
  EVT_HANDLE e; DWORD n;
  if (!EvtNext(q, 1, &e, 2000, 0, &n)) { printf("next err %lu\n", GetLastError()); return 0; }
  for (int k = 0; k < 3; ++k) {
    EVT_HANDLE c = k < 2 ? EvtCreateRenderContext(5, k ? b : a, EvtRenderContextValues) : EvtCreateRenderContext(0, nullptr, EvtRenderContextUser);
    printf("context %d %p err %lu\n", k, c, c ? 0 : GetLastError());
    if (!c) continue;
    static EVT_VARIANT v[512]; DWORD bytes = 0, count = 0;
    BOOL ok = EvtRender(c, e, EvtRenderEventValues, sizeof(v), v, &bytes, &count);
    printf("render %d err %lu count %lu\n", ok, ok ? 0 : GetLastError(), count);
    for (DWORD i = 0; ok && i < count && i < 9; ++i) {
      printf(" [%lu] type %lu ", i, v[i].Type);
      if (v[i].Type == EvtVarTypeString) printf("%ls", v[i].StringVal);
      else if (v[i].Type) printf("%llx", v[i].UInt64Val);
      printf("\n");
    }
  }
}
