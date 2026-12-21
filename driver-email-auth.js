/* Existing-account email authentication. Uses the same client and admin RPC as app.js. */
(function (root) {
  "use strict";
  function createDriverEmailAuth(client, redirectTo) {
    if (!client?.auth || new URL(redirectTo).protocol !== "https:") throw Error("인증 설정을 확인해 주세요.");
    const normalize = value => String(value || "").trim().toLowerCase();
    const valid = email => email.length <= 254 && /^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email);
    const unwrap = ({data,error}) => { if (error) throw Error(error.message || "인증 요청 실패"); return data; };
    const hasKakao = user => (user.identities || []).some(i => i.provider === "kakao") || (user.app_metadata?.providers || []).includes("kakao");
    const state = user => ({
      uid:user.id, email:normalize(user.email), pendingEmail:normalize(user.new_email),
      confirmed:!!user.email && !!user.email_confirmed_at && !user.new_email,
      kakao:hasKakao(user)
    });
    async function requireAdmin(expectedUid) {
      const {user} = unwrap(await client.auth.getUser());
      if (!user?.id || (expectedUid && user.id !== expectedUid)) throw Error("기존 기사님 계정으로 다시 로그인해 주세요.");
      if (unwrap(await client.rpc("taxi_is_admin")) !== true) throw Error("승인된 기사님만 이용할 수 있습니다.");
      const {session} = unwrap(await client.auth.getSession());
      if (session?.user?.id !== user.id) throw Error("로그인 계정이 변경되었습니다. 다시 확인해 주세요.");
      return user;
    }
    async function account(uid) { return state(await requireAdmin(uid)); }
    async function requestEmail(rawEmail,uid) {
      if (!uid) throw Error("계정을 먼저 확인해 주세요.");
      const user = await requireAdmin(uid), email = normalize(rawEmail);
      if (!hasKakao(user)) throw Error("기존 카카오 계정으로 로그인해 주세요.");
      if (!valid(email)) throw Error("올바른 이메일 주소를 입력해 주세요.");
      if (user.email) throw Error("이미 등록된 이메일은 이 화면에서 변경할 수 없습니다.");
      // A pending, unverified address can be replaced by the signed-in owner.
      // An existing registered address must never be overwritten by this screen.
      const {user:updated} = unwrap(await client.auth.updateUser({email},{emailRedirectTo:redirectTo}));
      if (updated?.id !== uid) throw Error("기존 계정을 확인할 수 없습니다.");
      return {uid,email};
    }
    async function setPassword(password, confirmation, uid, email) {
      if (!uid || !email) throw Error("계정 및 이메일을 먼저 확인해 주세요.");
      const user = await requireAdmin(uid), current = state(user);
      if (!current.kakao || !current.confirmed || current.email !== normalize(email)) throw Error("기존 계정의 이메일 인증을 먼저 완료해 주세요.");
      if (typeof password !== "string" || password.length < 12 || new TextEncoder().encode(password).length > 72 || password !== confirmation)
        throw Error("12자 이상(UTF-8 72바이트 이하)으로 입력하고 비밀번호를 동일하게 확인해 주세요.");
      const {user:updated} = unwrap(await client.auth.updateUser({password}));
      if (updated?.id !== uid) throw Error("기존 계정을 확인할 수 없습니다.");
      return state(updated);
    }
    async function signInEmail(rawEmail,password) {
      const email = normalize(rawEmail);
      if (!valid(email) || !password) throw Error("이메일과 비밀번호를 확인해 주세요.");
      const {user} = unwrap(await client.auth.signInWithPassword({email,password}));
      try {
        if (!user?.id) throw Error("로그인에 실패했습니다.");
        const current = await requireAdmin(user.id);
        if (!current.email_confirmed_at || normalize(current.email) !== email) throw Error("인증된 이메일만 이용할 수 있습니다.");
        return state(current);
      } catch (e) {
        await client.auth.signOut({scope:"local"});
        throw e;
      }
    }
    return Object.freeze({account,requestEmail,setPassword,signInEmail});
  }
  root.createDriverEmailAuth = createDriverEmailAuth;
  if (typeof module !== "undefined" && module.exports) module.exports = {createDriverEmailAuth};
})(typeof window !== "undefined" ? window : globalThis);
