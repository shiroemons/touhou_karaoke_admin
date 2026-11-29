// 進捗の状態から次にすることを決める。
// poll: 少し待って読み直す / finish: 終わったので画面全体を読み直して結果を出す / stop: 何もしない（状態不明など）
const ACTIVE_STATES = ["pending", "queued", "running"]
const FINISHED_STATES = ["completed", "partial", "failed"]

export function progressStep(state) {
  if (ACTIVE_STATES.includes(state)) return "poll"
  if (FINISHED_STATES.includes(state)) return "finish"
  return "stop"
}
