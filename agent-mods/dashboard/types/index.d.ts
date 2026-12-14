// A command the model sent to the background: its log's last meaningful line, not the whole stream.
export type BgTask = {
  id: string
  desc: string
  file: string
  last: string
  // How many polls in a row the last line stayed the same once its clock times are dropped.
  repeats: number
  state: 'running' | 'done' | 'failed'
  startedAt: number
  endedAt?: number
}

// A tuios agent this session started (its parent is this session), as tuios list-agents reports it.
export type CrewAgent = { window: string; session: string; name: string; state: string; needsYou: boolean; now: string }
export type Crew = { agents: CrewAgent[]; subagents: number }

declare module 'claude-code' {
  interface PluginState {
    dashboard: { bg: BgTask[]; crew: Crew }
    // nudge-band stays optional: same shape as its own contract, zero counts when it is not installed.
    'nudge-band': { nudges: { standup: number; retro: number } }
  }
}
