// 編集のダイアログ（controllers/edit_dialog_controller）の、DOM に触らない判断と文言

// 変えた値があるまま閉じるときの確認（一括編集の離脱確認 bulk_edit/leave_guard と同じ言い方にそろえる）
export const DISCARD_MESSAGE = "保存していない入力があります。閉じますか？"
export const DISCARD_DETAIL = "閉じると、入れた値は消えます。"
export const DISCARD_LABEL = "閉じる"

// 変えたかを比べるときに外す名前。authenticity_token は、Rails がフォームを描くたびに別の値で包む。
// 比べると、保存できずに描き直したあとは、何も変えていなくても「変えた」になる
const UNCOMPARED_NAMES = new Set(["authenticity_token"])

// フォームの値（new FormData(form) の組）を、比べられる 1 つの文字列にする
export const comparableValues = (entries) =>
  JSON.stringify(Array.from(entries, ([name, value]) => [name, String(value)]).filter(([name]) => !UNCOMPARED_NAMES.has(name)))

// 日本語入力の変換中の Esc か。変換の取り消しなので、IME のもの
// （isComposing は Chrome・Firefox。Safari は変換を終える keydown で isComposing を立てず、keyCode を 229 にする）
export const composingEscape = (event) => event.key === "Escape" && (event.isComposing || event.keyCode === 229)

// ダイアログを閉じる Esc か。変換中の Esc と、中の部品（候補の一覧など）が先に受けて止めた Esc は、閉じない
export const closesOnEscape = (event) => event.key === "Escape" && !event.defaultPrevented && !composingEscape(event)

// 開いたときとフォームの値が違うか。開いたときの値（initial）がまだないとき（読み込み中）は、変えていないものとして扱う
export const changedSince = (initial, current) => initial !== undefined && current !== initial
