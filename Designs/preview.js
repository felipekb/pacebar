const $ = selector => document.querySelector(selector)
const panel = $('#panel')
const statusButton = $('#status')
const mode = {layout: 'forecast', theme: matchMedia('(prefers-color-scheme: dark)').matches ? 'dark' : 'light'}
const choices = {
  forecast: 'Forecast · See what you’ll leave unused and how much to use per day.',
  dials: 'Dials · Compare the two allowances side by side.',
  compact: 'Compact · Keep the menu bar small and expand a row for details.'
}
const glyph = path => `<svg viewBox="0 0 24 24" aria-hidden="true"><path d="${path}"/></svg>`
const clock = glyph('M21 12a9 9 0 1 1-18 0 9 9 0 1 1 18 0M12 7v5l3 2')
const chevron = glyph('m9 5 7 7-7 7')
const number = x => Math.round(x).toLocaleString('en-US')
function pct(ratio) {
  if (ratio > 0 && ratio < .01) return '&lt;1%'
  if (ratio > .99 && ratio < 1) return '&gt;99%'
  return `${Math.round(ratio * 100)}%`
}
const ring = ratio => `<svg class="ring" viewBox="0 0 100 100"><circle cx="50" cy="50" r="42"/><circle cx="50" cy="50" r="42" pathLength="100" stroke-dasharray="${ratio * 100} 100"/></svg>`
let detail
let refreshed = false
function providers() {
  const scenario = $('#scenario').value
  const used = {today: [14570, 300], steady: [38250, 1905], low: [39880, 1965], offline: [14570, 300]}[scenario]
  return ['codex', 'claude'].map((id, index) => {
    const limit = [40000, 2000][index]
    const remaining = limit - used[index]
    const pace = used[index] / 29.75
    const forecast = pace * 31
    const left = remaining / limit
    return {
      id, name: ['Codex', 'Claude Code'][index], plan: ['Business', 'Enterprise'][index],
      used: used[index], limit, remaining, left, pace, forecast, target: remaining / 1.25,
      logo: `<i class="logo ${id}" aria-hidden="true"></i>`, over: forecast > limit,
      summary: forecast > limit ? `Out in ${Math.round(24 * remaining / pace)}h` : `${pct(forecast / limit)} used`,
      surplus: forecast > limit ? `${number(forecast - limit)} over target` : `${number(limit - forecast)} unused`
    }
  })
}

function showProvider(p) {
  const identity = `<span class="identity">${p.logo}${p.name}${chevron}</span>`
  const heading = `<div class="row">${identity}<span class="remaining">${pct(p.left)} <small>left</small></span></div>`
  const track = `<div class="track"><i></i></div>`
  const stats = `<div class="stats">
    <div><span class="small">By reset at this pace</span><strong class="${p.over ? 'warn' : ''}">${p.summary}</strong><span class="small">${p.surplus}</span></div>
    <div><span class="small">Daily target</span><strong>${number(p.target)} / day</strong><span class="small">${number(p.pace)} / day now</span></div>
  </div>`
  const content = {
    forecast: `${heading}${track}<div class="balance">${number(p.remaining)} of ${number(p.limit)} credits left</div>${stats}`,
    dials: `${identity}<div class="dial">${ring(p.left)}<b class="remaining">${pct(p.left)}<small>left</small></b></div><div class="balance">${number(p.remaining)} credits left</div>${stats}`,
    compact: `${heading}${track}<div class="subhead"><span class="${p.over ? 'warn' : ''}">${p.over ? p.summary : `${p.summary} by reset`}</span><span>Target ${number(p.target)}/day</span></div>`
  }[mode.layout]
  return `<button class="provider ${p.id} ${p.left < .1 ? 'low' : ''}" data-provider="${p.id}" style="--left:${p.left * 100}%">${content}</button>`
}

function showDetail(p) {
  const row = (label, value) => `<div class="row"><span class="secondary">${label}</span><b>${value}</b></div>`
  return `<div class="head"><button class="back" data-back>${glyph('m15 5-7 7 7 7')} ${p.name}</button><span class="time">${p.plan}</span></div>
    <div class="provider detail ${p.id}" style="--left:${100 * p.left}%">
      <h3>${number(p.remaining)} credits left</h3>
      <div class="track"><i></i></div>
      ${row('Used', `${number(p.used)} of ${number(p.limit)}`)}
      ${row('Daily average', `${number(p.pace)} credits`)}
      ${row('Projected by reset', `${pct(p.forecast / p.limit)} · ${p.surplus}`)}
      ${row('Daily target', `${number(p.target)} credits`)}
      ${row(p.id === 'claude' ? 'Estimated reset' : 'Reset', 'Dec 31, 9:00 PM')}
      <p class="secondary">At this month’s average, ${p.over ? 'you’ll reach the limit before reset.' : `you’ll have ${pct(1 - p.forecast / p.limit)} left at reset.`} The daily target uses the rest over the next 30 hours.</p>
    </div>`
}

function positionPanel() {
  const desktop = $('.desktop').getBoundingClientRect()
  const button = statusButton.getBoundingClientRect()
  const space = Math.max(0, (desktop.width - panel.offsetWidth) / 2 - 10)
  panel.style.left = `${Math.max(-space,Math.min(space,button.x + button.width / 2 - desktop.x - desktop.width / 2))}px`
}

function render() {
  const data = providers()
  const offline = $('#scenario').value === 'offline'
  const selected = data.find(p => p.id === detail)
  document.documentElement.dataset.appearance = mode.theme
  document.querySelectorAll('.switch button').forEach(button => {
    button.setAttribute('aria-pressed', button.dataset.layout === mode.layout || button.dataset.theme === mode.theme)
  })
  $('#description').textContent = choices[mode.layout]
  statusButton.setAttribute('aria-label', data.map(p => `${p.name} ${number(p.remaining)} credits left`).join(', '))
  statusButton.innerHTML = data.map(p => mode.layout === 'compact'
    ? `<span class="mini-ring" aria-label="${p.name} ${pct(p.left)} left">${ring(p.left)}</span>`
    : `<span>${p.logo}${pct(p.left)}</span>`).join('') + (offline ? '!' : '')
  const cards = data.map(showProvider).join('')
  const risk = data.some(p => p.over)
  const hint = risk ? 'Both may run out early' : data.every(p => p.forecast / p.limit < .9) ? 'Room to use more on both plans' : ''
  const signal = !offline && mode.layout !== 'compact' && hint ? `<div class="signal ${risk ? 'warn' : ''}">${glyph(risk ? 'M12 3 2 20h20L12 3Zm0 6v4m0 3v.1' : 'M21 12a9 9 0 1 1-18 0 9 9 0 1 1 18 0M9 15l6-6M9 9h6v6')}${hint}</div>` : ''
  const header = `<div class="head">December forecast<span class="time">${clock} ≈1d 6h left</span></div>${signal}`
  const footer = `<div class="foot"><span class="fresh"><i></i>${offline ? 'Offline · last checked 18m ago' : refreshed ? 'Updated just now' : 'Updated 2m ago'}</span>
    <button class="tool" title="Refresh preview" aria-label="Refresh preview" data-refresh>${glyph('M20 11a8 8 0 1 0-2 6.5M20 4v7h-7')}</button>
    <button class="tool" title="Preview menu" aria-label="Preview menu" data-more>${glyph('M5 12a1 1 0 1 1-2 0 1 1 0 1 1 2 0M13 12a1 1 0 1 1-2 0 1 1 0 1 1 2 0M21 12a1 1 0 1 1-2 0 1 1 0 1 1 2 0')}</button></div>`
  panel.className = `${selected || detail === 'options' ? 'forecast' : mode.layout} ${offline ? 'stale' : ''}`
  const options = `<div class="head"><button class="back" data-back>${glyph('m15 5-7 7 7 7')} Layout</button></div>` +
    Object.keys(choices).map(key => `<button data-layout="${key}" class="provider">${key[0].toUpperCase()+key.slice(1)} ${mode.layout === key ? '✓' : ''}</button>`).join('')
  panel.innerHTML = detail === 'options' ? options : selected ? showDetail(selected) + footer :
    `${header}<div class="${mode.layout === 'dials' ? 'dial-grid' : ''}">${cards}</div>${footer}`
  positionPanel()
}

function toggle(visible) {
  panel.hidden = !visible
  statusButton.setAttribute('aria-expanded', visible)
  detail = undefined
  render()
}
document.addEventListener('click', event => {
  const button = event.target.closest('button')
  if (!button) {
    if (event.target.closest('.desktop') && !event.target.closest('#panel')) toggle(false)
    return
  }
  const {layout, theme, provider} = button.dataset
  if (button === statusButton) return toggle(panel.hidden)
  if (layout) { mode.layout = layout; return toggle(true) }
  if (theme) mode.theme = theme
  if (provider) detail = provider
  if ('back' in button.dataset) detail = undefined
  if ('more' in button.dataset) detail = 'options'
  if ('refresh' in button.dataset) {
    refreshed = true
    if ($('#scenario').value === 'offline') $('#scenario').value = 'today'
  }
  render()
})
$('#scenario').addEventListener('change', () => { refreshed = false; toggle(true) })
document.addEventListener('keydown', event => {
  if (event.key === 'Escape') detail ? (detail = undefined, render()) : toggle(false)
})
window.addEventListener('resize', positionPanel)
render()
