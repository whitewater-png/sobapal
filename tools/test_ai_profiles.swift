import Foundation
@main struct ProfileChecks {
 static func main() throws {
  for p in AIProvider.allCases {var a=AIProfile();a.provider=p;a.base=p.base;a.useKey=p.requiresKey; if p != .custom { _ = try a.validated() }}
  var a=AIProfile();a.provider = .custom
  for base in ["http://example.org/v1","https://example.org/v1?value","https://user@example.org","https://example.org/v1#x","https://example.org/../v1","http://127.0.0.1.e.org"] {a.base=base;precondition((try? a.validated()) == nil)}
  a.base="http://127.0.0.1:1234/v1";a.useKey=true;precondition((try? a.validated()) == nil)
  a.provider = .openAI;a.base="https://example.org";precondition((try? a.validated()) == nil)
  // NVIDIA NIM
  var n=AIProfile();n.provider = .nvidia;n.base=AIProvider.nvidia.base;n.useKey=true;n.model="nvidia/nemotron-3.5-lightning-30b-a3b"
  precondition(AIProvider.nvidia.requiresKey && !AIProvider.nvidia.editable && AIProvider.nvidia.base == "https://integrate.api.nvidia.com/v1")
  n.maxTokens=16384; precondition((try? n.validated()) != nil)
  n.maxTokens=16385; precondition((try? n.validated()) == nil)
  n.maxTokens=4097; precondition((try? n.validated()) != nil)
  var o=n;o.provider = .openAI;o.base=AIProvider.openAI.base;o.maxTokens=4097; precondition((try? o.validated()) == nil)
  o.maxTokens=4096; o.thinking=true; o.reasoningBudget=512; let ov=try o.validated(); precondition(ov.thinking == nil && ov.reasoningBudget == nil)
  n.maxTokens=4096; n.thinking=true; n.reasoningBudget=4032; precondition((try? n.validated()) != nil)
  n.reasoningBudget=4033; precondition((try? n.validated()) == nil)
  n.reasoningBudget=63; precondition((try? n.validated()) == nil)
  n.reasoningBudget=nil; let dv=try n.validated(); precondition(dv.reasoningBudget == 1024)
  n.maxTokens=1024; precondition((try? n.validated()) == nil)   // 既定 1024 + 64 が収まらない
  n.thinking=false; n.reasoningBudget=9999; let fv=try n.validated(); precondition(fv.thinking == false && fv.reasoningBudget == nil)
  n.thinking=nil; let nv0=try n.validated(); precondition(nv0.thinking == nil)
  n.base="http://127.0.0.1:1/v1"; precondition((try? n.validated()) == nil)
  n.base="https://example.org/v1"; precondition((try? n.validated()) == nil)
  // 旧保存形式（thinking 系なし）を読める
  var legacy=AIProfile(); legacy.model="x"
  var dict = try JSONSerialization.jsonObject(with:JSONEncoder().encode(legacy)) as! [String:Any]
  dict.removeValue(forKey:"thinking"); dict.removeValue(forKey:"reasoningBudget")
  let back = try JSONDecoder().decode(AIProfile.self,from:JSONSerialization.data(withJSONObject:dict))
  precondition(back == legacy && back.thinking == nil)
  print("OK nvidia profile")
  print("OK endpoints")
 }
}
