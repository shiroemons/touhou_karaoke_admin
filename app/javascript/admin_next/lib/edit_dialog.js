// 編集のダイアログ（controllers/edit_dialog_controller）の、DOM に触らない判断と文言

// 変えた値があるまま閉じるときの確認（一括編集の離脱確認 bulk_edit/leave_guard と同じ言い方にそろえる）
export const DISCARD_MESSAGE = "保存していない入力があります。閉じますか？"
export const DISCARD_DETAIL = "閉じると、入れた値は消えます。"
export const DISCARD_LABEL = "閉じる"

// ダイアログを閉じる Esc か。日本語入力の変換中の Esc は変換の取り消しなので、閉じない
// （isComposing は Chrome・Firefox。Safari は変換を終える keydown で isComposing を立てず、keyCode を 229 にする）
export const closesOnEscape = (event) => event.key === "Escape" && !event.isComposing && event.keyCode !== 229

// 開いたときとフォームの値が違うか。開いたときの値（initial）がまだないとき（読み込み中）は、変えていないものとして扱う
export const changedSince = (initial, current) => initial !== undefined && current !== initial
