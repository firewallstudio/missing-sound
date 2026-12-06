// Line icons drawn for this app (24×24, 2 px stroke), so the page needs no icon font.
const ICONS = {
  wave: '<path d="M4 10v4M8 6v12M12 3v18M16 7v10M20 10v4"/>',
  voices: '<circle cx="9" cy="8" r="3.5"/><path d="M2.5 20c.6-3.6 3.2-5.5 6.5-5.5s5.900 1.900 6.500 5.500M17 6.500c1.200 1.400 1.200 3.600 0 5M19.800 4.500c2.300 2.700 2.300 6.300 0 9"/>',
  parts: '<path d="M12 3 3 7.500l9 4.500 9-4.500L12 3zM3 12l9 4.500 9-4.500M3 16.500 12 21l9-4.500"/>',
  clock: '<circle cx="12" cy="12" r="9"/><path d="M12 7v5l3.500 2"/>',
  gear: '<circle cx="12" cy="12" r="3"/><path d="M12 2.500v3M12 18.500v3M2.500 12h3M18.500 12h3M5.300 5.300l2.100 2.100M16.600 16.600l2.100 2.100M5.300 18.700l2.100-2.100M16.600 7.400l2.100-2.100"/>',
  refresh: '<path d="M20 11a8 8 0 0 0-14.500-4.200L4 8.500M4 4v4.500h4.500M4 13a8 8 0 0 0 14.500 4.200l1.500-1.700M20 20v-4.500h-4.500"/>',
  play: '<path d="M7 4.500v15l12.500-7.500L7 4.500z" fill="currentColor" stroke-linejoin="round"/>',
  pause: '<path d="M8 5v14M16 5v14" stroke-width="3.500"/>',
  stop: '<rect x="6" y="6" width="12" height="12" rx="2" fill="currentColor"/>',
  trash: '<path d="M4 7h16M9.500 7V4.500h5V7M6.500 7l.8 12.500h9.400L17.500 7M10 11v5.500M14 11v5.500"/>',
  folder: '<path d="M3 7.500V18a1.500 1.500 0 0 0 1.500 1.500h15A1.500 1.500 0 0 0 21 18V9.500A1.500 1.500 0 0 0 19.500 8H12L10 5.500H4.500A1.500 1.500 0 0 0 3 7v.5z"/>',
  plus: '<path d="M12 5v14M5 12h14" stroke-width="2.500"/>',
  doc: '<path d="M6.500 3h8L19 7.500V20a1 1 0 0 1-1 1H6.500a1 1 0 0 1-1-1V4a1 1 0 0 1 1-1zM14 3v5h5M9 13h6M9 16.500h6"/>',
  docs: '<path d="M9 7.500h9.500a1 1 0 0 1 1 1V20a1 1 0 0 1-1 1H9a1 1 0 0 1-1-1V8.500a1 1 0 0 1 1-1zM5 16.500V4a1 1 0 0 1 1-1h9"/>',
  save: '<path d="M12 4v10.500M7.500 10.500l4.500 4.500 4.500-4.500M5 19.500h14"/>',
  merge: '<path d="M7 4v4.500c0 3 5 3.500 5 7V20M17 4v4.500c0 3-5 3.500-5 7M9 17.500l3 3 3-3"/>',
  check: '<circle cx="12" cy="12" r="9"/><path d="M8 12.300l2.800 2.800L16 9.500"/>',
  alert: '<path d="M12 3.500 2.500 20h19L12 3.500zM12 10v4.500M12 17.300v.2"/>',
  info: '<circle cx="12" cy="12" r="9"/><path d="M12 11v5.500M12 7.500v.2"/>',
  mic: '<rect x="9" y="3" width="6" height="11" rx="3"/><path d="M5.500 11.500a6.500 6.500 0 0 0 13 0M12 18v3"/>',
  chevron: '<path d="M9 5.500l6.500 6.500L9 18.500" stroke-width="2.500"/>',
  x: '<path d="M6 6l12 12M18 6 6 18" stroke-width="2.500"/>',
  sparkles: '<path d="M10 4l1.700 4.800L16.500 10.500l-4.800 1.700L10 17l-1.700-4.800L3.500 10.500l4.800-1.700L10 4zM18 14l.9 2.100 2.100.9-2.100.9L18 20l-.9-2.100L15 17l2.100-.9L18 14z"/>',
  person: '<circle cx="12" cy="8" r="4"/><path d="M4.500 20.500c.8-4 3.800-6 7.500-6s6.700 2 7.500 6"/>',
  download: '<circle cx="12" cy="12" r="9"/><path d="M12 7.500v8M8.500 12.500l3.500 3.500 3.500-3.500"/>',
  sliders: '<path d="M4 7h9M17 7h3M4 12h3M11 12h9M4 17h11M19 17h1"/><circle cx="15" cy="7" r="2"/><circle cx="9" cy="12" r="2"/><circle cx="17" cy="17" r="2"/>',
  chip: '<rect x="6" y="6" width="12" height="12" rx="2"/><path d="M9.500 3v3M14.500 3v3M9.500 18v3M14.500 18v3M3 9.500h3M3 14.500h3M18 9.500h3M18 14.500h3"/>',
  speaker: '<path d="M4 9.500v5h3.500L12 18.500v-13L7.500 9.500H4zM15.500 9a4 4 0 0 1 0 6M18 6.500a7.500 7.500 0 0 1 0 11"/>',
  bulb: '<path d="M9 17.500h6M10 20.500h4M12 3.500a6 6 0 0 0-3.500 10.900c.6.5 1 1.200 1 2v1.100h5v-1.100c0-.8.4-1.500 1-2A6 6 0 0 0 12 3.500z"/>',
}

function icon(name, size = 14) {
  return `<svg class="icon" width="${size}" height="${size}" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round">${ICONS[name] || ''}</svg>`
}

if (typeof module !== 'undefined') module.exports = { ICONS, icon }
