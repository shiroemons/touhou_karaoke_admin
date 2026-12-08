// 画面の好み（幅など）を残す cookie。名前と値はサーバーの定義（Admin::DisplayPreferences）から data 属性で受け取る。
// path=/ を付けないと、書いた画面の階層ごとに別の cookie になり、ほかの画面に効かなかったり、古い値が勝ったりする
const ONE_YEAR = 60 * 60 * 24 * 365

export const preferenceCookie = (name, value) => `${name}=${encodeURIComponent(value)}; path=/; max-age=${ONE_YEAR}; samesite=lax`

export const rememberPreference = (name, value) => {
  document.cookie = preferenceCookie(name, value)
}
