// 「同じ名前のサークルか」を見るキー。サーバーの Circle.same_name_key と同じ規則にする
// （NFKC → 小文字 → 波線の文字をそろえる → 空白を除く）。ひらがなとカタカナは同じとみなさない
const WAVE_DASHES = /[~〜～∼]/g

export const circleNameKey = (name) => String(name ?? "")
  .normalize("NFKC")
  .toLowerCase()
  .replace(WAVE_DASHES, "~")
  .replace(/\s+/g, "")
