// Génère les images du jeu (style « Relief doux ») à partir de dessins SVG.
// Lancer depuis la racine du dépôt : node tools/art/gen_art.js   (nécessite Playwright)
// Sorties : assets/atlas.png, assets/carte.png, assets/sols/*.png, scripts/art_atlas.gd
const fs = require('fs');
const { chromium } = require('playwright');
const R = (x, y, w, h, f, r = 0, e = '') => `<rect x="${x}" y="${y}" width="${w}" height="${h}" rx="${r}" fill="${f}" ${e}/>`;
const C = (x, y, r, f, e = '') => `<circle cx="${x}" cy="${y}" r="${r}" fill="${f}" ${e}/>`;
const E = (x, y, a, b, f, e = '') => `<ellipse cx="${x}" cy="${y}" rx="${a}" ry="${b}" fill="${f}" ${e}/>`;
const P = (d, f, e = '') => `<path d="${d}" fill="${f}" ${e}/>`;
const L = (d, s, w, e = '') => `<path d="${d}" fill="none" stroke="${s}" stroke-width="${w}" stroke-linecap="round" stroke-linejoin="round" ${e}/>`;
const G = (t, s) => `<g transform="${t}">${s}</g>`;
const defs = `<defs>
<linearGradient id="fu" x1="0" x2="1"><stop offset="0" stop-color="#cfd8e6"/><stop offset=".35" stop-color="#fff"/><stop offset="1" stop-color="#b9c5d8"/></linearGradient>
<linearGradient id="fg" x1="0" x2="1"><stop offset="0" stop-color="#d6d6d6"/><stop offset=".35" stop-color="#fff"/><stop offset="1" stop-color="#bdbdbd"/></linearGradient>
<linearGradient id="wg" x1="0" x2="0" y1="0" y2="1"><stop offset="0" stop-color="#eef2f8"/><stop offset="1" stop-color="#b4c0d3"/></linearGradient>
<linearGradient id="bv" x1="0" x2="0" y1="0" y2="1"><stop offset="0" stop-color="#fff"/><stop offset=".8" stop-color="#f1f1f1"/><stop offset="1" stop-color="#bdbdbd"/></linearGradient>
<filter id="b2" x="-50%" y="-50%" width="200%" height="200%"><feGaussianBlur stdDeviation="2"/></filter>
<filter id="b4" x="-50%" y="-50%" width="200%" height="200%"><feGaussianBlur stdDeviation="4"/></filter></defs>`;
// Une image : [nom, largeur, hauteur, pivot x, pivot y, svg (origine = pivot), échelle]
const S = [];
const add = (n, w, h, ox, oy, svg, k = 3) => S.push({ n, w, h, ox, oy, svg, k });
const SH = 'opacity=".28" filter="url(#b2)"';

// ---- Voyageurs : 6 couleurs × 4 apparences × 7 poses -------------------------
const SK = ['#f6cfa8', '#e0a878', '#a8704a', '#7a4b32'], HR = ['#7a4e2c', '#d9a441', '#34323f', '#4d362b'];
const CL = ['#ff7a59', '#1fb5a8', '#6c7ce0', '#f2b632', '#e05f9a', '#4caf6e'];
function man(c, k, h, pose, back, hat, long) {
  let g = '';
  const sit = pose === 'a';
  if (!sit) g += E(1, 12, 8.5, 3.6, '#4a3220', 'opacity=".25"');
  const l = pose === 1 ? [-2, 1] : pose === 2 ? [1, -2] : [0, 0];
  if (!sit) g += R(-5, 5, 4.2, 7 + l[0], '#34435a', 1.6) + R(.8, 5, 4.2, 7 + l[1], '#34435a', 1.6);
  if (long) g += R(-7.6, -13, 15.2, 13, h, 5);
  g += R(-7.5, -4, 15, sit ? 11 : 12, c, 5.5) + R(-7.5, -4, 5, sit ? 11 : 12, '#fff', 4, 'opacity=".18"') + P('M7.5 1V3A5.5 5.5 0 0 1 2 8H-2A5.500 5.500 0 0 1-7.500 3 9 6 0 0 0 7.500 1Z', '#000', 'opacity=".10"');
  if (sit) g += R(-6, 4, 5.4, 6, '#34435a', 2.4) + R(.6, 4, 5.4, 6, '#34435a', 2.4);
  g += C(0, -10, 7, k);
  if (back) g += C(0, -10.4, 7.3, h) + (long ? R(-6.500, -11, 13, 11, h, 4.5) : R(-3.2, -5, 6.4, 2.6, k, 1));
  else g += P('M-7.4-10A7.4 7.4 0 0 1 7.4-10C4-13-2-13.500-7.400-10Z', h) + C(-2.5, -8.600, .85, '#3a2a22') + C(2.5, -8.600, .85, '#3a2a22');
  if (hat === 'cap') g += P('M-8-12A8 7.500 0 0 1 8-12Z', '#23344c') + R(-9, -13, 18, 2.6, '#16243a', 1) + R(-1.5, -17, 3, 2.4, '#f2c14e', 1);
  if (hat === 'cook') g += R(-6, -19, 12, 7, '#fff', 3) + R(-6, -14, 12, 2.500, '#d9e0e8');
  return g;
}
CL.forEach((c, ci) => SK.forEach((k, ki) => {
  const w = 24, h = 38, o = [12, 21];
  [0, 1, 2].forEach(p => { add(`pax_${ci}_${ki}_f${p}`, w, h, ...o, man(c, k, HR[ki], p, 0, '', ki % 2 == 1)); add(`pax_${ci}_${ki}_b${p}`, w, h, ...o, man(c, k, HR[ki], p, 1, '', ki % 2 == 1)); });
  add(`pax_${ci}_${ki}_s`, w, h, ...o, man(c, k, HR[ki], 'a', 0, '', ki % 2 == 1));
}));
[['agent', '#3f5f93', 'cap', 1], ['agent2', '#3f5f93', 'cap', 2], ['cook', '#f4f6f9', 'cook', 0], ['vendeur', '#8a5ac2', '', 1]].forEach(a => add(a[0], 24, 38, 12, 21, man(a[1], SK[a[3]], HR[a[3]], 0, 0, a[2])));
add('valise', 14, 22, 7, 13, E(0, 7, 5.5, 2, '#4a3220', 'opacity=".22"') + L('M-2-3V-11H2V-3', '#2d3a4a', 1.3) + R(-4, -4, 8, 11, '#2d3a4a', 2) + R(-2.500, -1.500, 5, 1.500, '#8fa0b5'));
add('valise2', 14, 22, 7, 13, E(0, 7, 5.5, 2, '#4a3220', 'opacity=".22"') + L('M-2-3V-7H2V-3', '#5b371f', 1.6) + R(-5, -4, 10, 10, '#a5673a', 2) + R(-5, -.5, 10, 2, '#f0cf9a'));

// ---- Mobilier. Suffixe _t : calque gris clair, teinté dans le jeu ------------
const seat = (b, t) => [R(-11, -6, 24, 20, '#2b1c10', 5, 'opacity=".22"') + '', R(-12, -9, 24, 20, '#c9c9c9', 5) + R(-9, -4, 18, 13, '#fff', 4) + R(-12, -9, 24, 5, '#e4e4e4', 3)];
add('siege_o', 30, 28, 14, 12, seat()[0]); add('siege_t', 30, 28, 14, 12, seat()[1]);
const pot = E(2, 11, 12, 4.5, '#4a3220', 'opacity=".25"') + P('M-8 0H8L6 11H-6Z', '#c8553d') + R(-9, -2, 18, 4, '#dd6b50', 2) + [[-7, -8, '#3f9d57'], [7, -9, '#3f9d57'], [0, -14, '#57b86b'], [-3, -6, '#6bcb7e'], [4, -5, '#4caf6e']].map(l => E(l[0], l[1], 5.500, 7, l[2])).join('');
add('plante', 32, 40, 15, 23, pot);
const comptoir_o = R(-23, 3, 54, 14, '#4a3220', 5, SH) + '';
add('comptoir_o', 68, 34, 32, 14, comptoir_o);
add('comptoir_t', 68, 34, 32, 14, R(-26, -8, 52, 21, '#a4a4a4', 5) + R(-26, -8, 52, 15, '#fff', 5));
add('comptoir_d', 68, 34, 32, 14, R(-18, -5.500, 14, 9, '#26384f', 2) + R(-16.500, -4, 11, 5.500, '#8fd3f4', 1) + R(6, -4, 12, 6, '#fff', 1) + R(8, -2.500, 8, 1.200, '#b8c4d0'));
add('comptoir_s_o', 40, 32, 18, 14, R(-11, 3, 28, 12, '#4a3220', 5, SH));
add('comptoir_s_t', 40, 32, 18, 14, R(-14, -7, 28, 18, '#a4a4a4', 4) + R(-14, -7, 28, 13, '#fff', 4));
add('comptoir_s_d', 40, 32, 18, 14, R(-10, -5, 11, 8, '#26384f', 1.6) + R(-8.800, -3.800, 8.600, 5, '#8fd3f4', 1) + R(4, -3, 7, 5, '#fff', 1));
add('portique', 66, 62, 32, 24, R(-24, 24, 56, 7, '#4a3220', 3, SH) + R(-27, -14, 9, 42, '#8d9cb3', 3) + R(18, -14, 9, 42, '#8d9cb3', 3) + R(-25, -10, 3, 36, '#b7c3d6', 1.500) + R(20, -10, 3, 36, '#b7c3d6', 1.500));
add('portique_h', 66, 20, 32, 10, R(-29, -7, 58, 12, '#4a58b8', 4) + R(-29, -7, 58, 9, '#6c7ce0', 4) + C(0, -2.500, 2.600, '#8dffb0'));
add('tapis_x', 36, 68, 16, 32, R(-8, -24, 20, 56, '#4a3220', 4, SH) + R(-10, -28, 18, 56, '#4d5c72', 4) + [-24, -16, -8, 14, 21].map(y => R(-8, y, 14, 3.500, '#76869d', 1)).join('') + R(-7, -18, 12, 10, '#d95f7a', 2) + R(-7, 14, 12, 9, '#2f8f86', 2) + R(-13, -8, 24, 19, '#8d9cb3', 4) + R(-13, -8, 24, 7, '#b7c3d6', 3) + C(6, 5, 1.800, '#8dffb0'));
add('tapis_b', 84, 36, 40, 18, R(-32, -3, 72, 16, '#4a3220', 5, SH) + R(-35, -6, 70, 18, '#4d5c72', 5) + R(-33, -4, 66, 11, '#6c7d95', 3) + [-24, -8, 8, 24].map(x => L(`M${x}-3V6`, '#5a6a82', 1.500)).join('') + R(-24, -11, 14, 13, '#d95f7a', 2) + R(4, -13, 18, 15, '#2f8f86', 2) + R(4, -8, 18, 2, '#5fc2b6') + L('M-20-11V-14H-14V-11', '#a83d58', 1.500));
add('poteau', 14, 40, 6, 30, E(2, 6, 5, 2.200, '#4a3220', 'opacity=".3"') + R(-1.500, -20, 3, 26, '#c99a45', 1.500) + C(0, -21, 3.500, '#f0cf6a') + E(0, 6, 4.500, 2, '#a87c30'));
// Table avec quatre tabourets
add('table_o', 66, 66, 32, 32, [[-20, 0], [20, 0], [0, -18], [0, 18]].map(q => C(q[0] + 2, q[1] + 4, 7.500, '#4a3220', SH)).join('') + C(3, 6, 15, '#4a3220', SH));
add('table_t', 66, 66, 32, 32, [[-20, 0], [20, 0], [0, -18], [0, 18]].map(q => C(q[0], q[1] + 1.500, 7.500, '#a8a8a8') + C(q[0], q[1], 7.500, '#d8d8d8') + C(q[0], q[1] - .5, 5, '#fff')).join(''));
add('table_d', 66, 66, 32, 32, C(0, 1.800, 14, '#9a7330') + C(0, 0, 14, '#c99a45') + C(0, 0, 11.800, '#fff6e4') + C(-4, 1, 3.800, '#e6ecf2') + C(-4, 1, 2.500, '#8a5a2b') + C(5, -3, 3.200, '#e6ecf2') + C(5, -3, 2, '#4caf6e') + E(3, 5, 3, 1.600, '#e2a03a'));
// Bar : plateau étiré par le jeu (9 tranches fixes de 40)
add('bar_deco', 96, 24, 48, 16, [0, 1, 2, 3].map(i => i % 2 ? R(-40 + i * 26, -10, 9, 11, '#d7dee6', 2) + L(`M${-31 + i * 26}-7L${-27 + i * 26}-9`, '#9aa8b6', 1.800) + R(-37.500 + i * 26, -12, 4, 3, '#9aa8b6', 1) : R(-40 + i * 26, -7, 11, 8, '#fff', 2) + R(-38.500 + i * 26, -7, 8, 3, '#8a5a2b', 1) + C(-28 + i * 26, -3, 2.200, 'none', 'stroke="#fff" stroke-width="1.500"')).join(''));
add('vitrine', 44, 30, 20, 14, R(-15, 4, 38, 10, '#4a3220', 4, SH) + R(-18, -8, 36, 20, '#b8c6d6', 4) + R(-16, -6, 32, 12, '#e8f4fb', 3) + E(-9, 1, 4, 2.800, '#e2a03a') + E(0, 1, 4, 2.800, '#d95f7a') + E(9, 1, 4, 2.800, '#a5673a') + P('M-14-6H-4L-10 6H-16V-4Z', '#fff', 'opacity=".5"'));
// Rayonnages
add('rayon_o', 60, 40, 28, 18, R(-22, 4, 52, 14, '#4a3220', 4, SH) + R(-25, -14, 50, 28, '#7a4a28', 3) + R(-23, -12, 46, 10, '#96623a', 1.500) + R(-23, 0, 46, 10, '#96623a', 1.500));
add('rayon_t', 60, 40, 28, 18, [0, 1, 2, 3, 4, 5].map(i => R(-21 + i * 7.400, -11 + (i % 3), 5.600, 9 - (i % 3), i % 2 ? '#fff' : '#c4c4c4', 1) + R(-21 + i * 7.400, 1 + ((i + 1) % 3), 5.600, 9 - ((i + 1) % 3), i % 2 ? '#d0d0d0' : '#fff', 1)).join(''));
add('presentoir_o', 60, 34, 28, 16, R(-20, 2, 50, 12, '#4a3220', 5, SH));
add('presentoir_t', 60, 34, 28, 16, R(-24, -7, 48, 19, '#a4a4a4', 5) + R(-24, -7, 48, 13, '#fff', 5));
add('presentoir_d', 60, 34, 28, 16, R(-17, -10, 8, 11, '#ffe9b8', 1.500) + R(-15, -13, 4, 4, '#c99a45', 1) + R(-3, -8, 9, 9, '#8fd3f4', 1.500) + P('M9 1L12-9 18-9 20 1Z', '#f6cfe0') + L('M12-9Q15-13 18-9', '#c58aa5', 1.400));
// Étal avec auvent rayé
add('etal_o', 66, 52, 30, 28, R(-22, 6, 54, 13, '#4a3220', 4, SH) + R(-26, -8, 52, 24, '#7a4426', 3) + R(-26, -8, 52, 9, '#a86a3c', 2) + [['#e2a03a', -20], ['#4caf6e', -10], ['#d95f7a', 0], ['#f0cf6a', 10], ['#e07a3a', 20]].map(q => C(q[1], -1, 5, q[0]) + C(q[1] - 1.500, -2.500, 1.500, '#fff', 'opacity=".45"')).join(''));
const awn = f => { let g = ''; for (let k = 0; k < 7; k++) if (f(k)) g += P(`M${-29.4 + k * 8.400}-24h8.400v14a4.200 4.200 0 0 1-8.400 0z`, k % 2 ? '#fff8ea' : 'url(#bv)'); return g; };
add('etal_t', 66, 52, 30, 28, awn(k => k % 2 == 0)); add('etal_d', 66, 52, 30, 28, awn(k => k % 2 == 1) + R(-29.400, -25, 58.800, 3, '#000', 1.500, 'opacity=".12"'));
// Canapé
add('canape_o', 64, 48, 30, 22, R(-23, -8, 52, 32, '#1f2f3a', 9, SH));
add('canape_t', 64, 48, 30, 22, R(-26, -15, 52, 33, '#8f8f8f', 9) + R(-26, -17, 52, 32, '#bdbdbd', 9) + R(-20, -7, 19, 19, '#fff', 5) + R(1, -7, 19, 19, '#fff', 5) + R(-22, -16, 44, 6, '#d2d2d2', 3));
add('gueridon', 30, 30, 14, 14, C(1.500, 4, 10, '#4a3220', SH) + C(0, 1.500, 10, '#9a7330') + C(0, 0, 10, '#c99a45') + C(0, 0, 8, '#fff0cf') + C(0, 0, 3, '#d95f7a') + C(3, -3, 2.500, '#4caf6e'));
// Jeux et surf
add('jeu_tobo', 64, 54, 30, 28, R(-22, 6, 54, 14, '#4a3220', 5, SH) + R(-26, -14, 18, 30, '#d95f7a', 3) + R(-26, -14, 18, 6, '#f08aa0', 3) + [-5, 1, 7].map(y => R(-23, y, 12, 2.500, '#fff', 1)).join('') + P('M-9-12C6-12 6 8 24 8V18C-2 18 0-2-9-2Z', '#2fa6d1') + P('M-9-12C6-12 6 8 24 8V11C2 11 4-9-9-9Z', '#8fdcf4') + P('M-30-14L-17-26-4-14Z', '#f2b632') + P('M-17-26L-4-14H-17Z', '#d99a1c'));
add('jeu_cubes', 40, 34, 18, 18, E(1, 9, 16, 4, '#4a3220', SH) + R(-15, -4, 13, 13, '#4caf6e', 2) + R(-15, -4, 13, 4, '#7bd298', 2) + R(0, -4, 13, 13, '#6c7ce0', 2) + R(0, -4, 13, 4, '#9aa6f2', 2) + R(-8, -15, 13, 13, '#f2b632', 2) + R(-8, -15, 13, 4, '#ffd873', 2));
add('ballon', 24, 24, 11, 12, E(1, 8, 8, 2.500, '#4a3220', 'opacity=".25"') + C(0, 0, 8.500, '#fff') + P('M0-8.500A8.500 8.500 0 0 1 7.400 4.200L0 0Z', '#ff7a59') + P('M0 0L-7.400 4.200A8.500 8.500 0 0 1-7.400-4.200Z', '#2fa6d1') + C(0, 0, 2, '#fff') + C(-3, -4, 1.800, '#fff', 'opacity=".7"'));
add('surf', 78, 54, 36, 28, R(-28, 10, 62, 10, '#4a3220', 4, SH) + R(-32, 8, 64, 9, '#8a5530', 3) + R(-32, 8, 64, 4, '#b5784a', 2) + [['#ff7a59', '#fff'], ['#1fb5a8', '#ffe08a'], ['#f2b632', '#fff'], ['#6c7ce0', '#ffb3a0']].map((c, i) => G(`translate(${-24 + i * 16} -5)`, E(0, 0, 6, 19, c[0]) + R(-1.200, -18, 2.400, 36, c[1], 1.200) + E(-2.500, -4, 1.200, 9, '#fff', 'opacity=".35"'))).join(''));
const tapisD = t => R(-68, -18, 136, 36, t ? '#fff' : 'none', 3) + (t ? '' : R(-64, -14, 128, 28, 'none', 2, 'stroke="#f2c14e" stroke-width="2"') + [0, 1, 2, 3, 4].map(i => P(`M${-48 + i * 24}-10l9 10-9 10-9-10z`, i % 2 ? '#fff3dc' : '#f2c14e')).join(''));
add('tapis_t', 140, 40, 70, 20, tapisD(1), 2.2); add('tapis_d', 140, 40, 70, 20, tapisD(0), 2.2);
add('cadenas', 34, 38, 17, 21, L('M-7-3V-9A7 7 0 0 1 7-9V-3', '#8d8272', 4) + R(-13, -4, 26, 21, '#7d7262', 5) + R(-13, -4, 26, 17, '#a59a88', 5) + C(0, 3, 3, '#5f5649') + R(-1.200, 3, 2.400, 6, '#5f5649', 1));

// ---- Extérieur ---------------------------------------------------------------
add('palmier', 64, 64, 30, 30, E(5, 9, 21, 12, '#20331f', SH) + [0, 51, 103, 154, 206, 257, 309].map(a => G(`rotate(${a})`, P('M0 0C6-9 17-9 27 1 17-1 8 3 0 0Z', a % 2 ? '#3f9d57' : '#57b86b') + L('M3-1Q14-5 24 0', '#2f7d45', .9))).join('') + C(0, 0, 4, '#9b6b3e') + C(3, 2, 2.200, '#7a4f2a'));
add('arbre', 60, 60, 28, 28, C(5, 8, 19, '#20331f', SH) + C(0, 0, 19, '#4a9a58') + [[-7, -7, 11, '#5db56c'], [8, -4, 10, '#58ad66'], [-2, 8, 10, '#52a561'], [-4, -9, 6, '#7fce8a']].map(q => C(...q)).join(''));
add('sapin', 60, 60, 28, 28, C(5, 8, 17, '#20331f', SH) + [19, 14, 9, 4.500].map((r, i) => { let d = ''; for (let k = 0; k < 18; k++) { const a = k * Math.PI / 9, q = k % 2 ? r * .74 : r; d += (k ? 'L' : 'M') + (Math.cos(a) * q).toFixed(1) + ' ' + (Math.sin(a) * q).toFixed(1); } return P(d + 'Z', ['#2f7a4f', '#3b8f5e', '#4aa56f', '#eef6f4'][i]); }).join(''));
// Bus vu de dessus, avant à droite (76 × 32)
add('bus_o', 96, 52, 46, 24, R(-36, -11, 76, 32, '#0c1420', 9, 'opacity=".4" filter="url(#b2)"'), 3);
add('bus_t', 96, 52, 46, 24, R(-38, -16, 76, 32, '#b4b4b4', 9) + R(-38, -16, 75, 29, '#fff', 9), 3);
add('bus_d', 96, 52, 46, 24, R(-31, -11, 50, 20, '#fff', 5, 'opacity=".38"') + [-26, -11, 4].map(x => R(x, -6, 10, 10, '#fff', 2.500, 'opacity=".6"')).join('') + P('M27-12Q33-11 33-1.500 33 8 27 9Z', '#1e3450') + P('M28-10Q31-9 31-4L28-3Z', '#5b83a8') + C(36, -11, 2.200, '#fff6c4') + C(36, 9, 2.200, '#fff6c4') + R(-38, -11, 2.500, 5, '#ff5a4a', 1) + R(-38, 4, 2.500, 5, '#ff5a4a', 1), 3);
// Avion, nez vers le bas : origine au centre, comme dans la simulation (nez à +120)
const wing = 'M-10-10L-86 40V62L-10 30ZM10-10L86 40V62L10 30Z'.replace(/(-?\d+) (-?\d+)/g, '$1 $2');
const W = 'M-10 10L-88-40V-62L-10-34ZM10 10L88-40V-62L10-34Z';
const TA = 'M-10-114L-38-136V-151L-10-142ZM10-114L38-136V-151L10-142Z', FU = 'M-17-152V70C-17 98-9 118 0 121 9 118 17 98 17 70V-152Z';
add('avion_o', 200, 300, 96, 158, `<g opacity=".34" filter="url(#b4)" transform="translate(9 12)">${P(W, '#0c1626')}${P(FU, '#0c1626')}${P(TA, '#0c1626')}</g>`, 1.6);
add('avion_b', 200, 300, 96, 158, [-52, 52].map(d => R(d - 8, -34, 16, 34, '#7e8da4', 7) + R(d - 8, -34, 6, 34, '#a9b6ca', 4)).join('') + P(W, 'url(#wg)') + L('M-14-8L-84-46M14-8L84-46', '#a3b1c7', 1.500, 'opacity=".8"') + P(FU, 'url(#fu)') + P('M-10 92Q0 84 10 92L6 104Q0 99-6 104Z', '#27405f') + P('M-7 93Q-3 90 0 90L-3 99-5 100Z', '#6f9cc4'), 2.4);
add('avion_t', 200, 300, 96, 158, P('M-88-40V-62L-74-57V-31ZM88-40V-62L74-57V-31Z', '#fff') + P(TA, 'url(#bv)') + [-52, 52].map(d => R(d - 8, -11, 16, 12, '#fff', 6)).join('') + R(-3.500, -152, 7, 52, '#fff', 3.500) + R(-17, 58, 3, 12, '#fff') + P('M-17 60V70L-16 82Q0 74 16 82L17 70V60Q0 53-17 60Z', 'url(#fg)'), 2.4);

// ---- Icônes d'interface (24 × 24) --------------------------------------------
const ic = {};
ic.piece = C(0, 1.500, 12, '#c98a12') + C(0, 0, 12, '#f2b632') + C(0, 0, 8.500, 'none', 'stroke="#c98a12" stroke-width="1.600"') + P('M0-5L1.600-1.600 5-1.200 2.500 1.300 3.200 5 0 3.200-3.200 5-2.500 1.300-5-1.200-1.600-1.600Z', '#c98a12') + P('M-9.500-4A10.500 10.500 0 0 1-2-10.300L-1-8.400A8.500 8.500 0 0 0-7.600-3Z', '#fff', 'opacity=".55"');
ic.gemme = P('M-11-3L-6-10H6L11-3 0 11Z', '#9a6bf2') + P('M-11-3H11L0 11Z', '#7d4be0') + P('M-5-3L0-10 5-3 0 11Z', '#c3a4ff');
const w = '#fff';
ic.lignes = P('M0-12C-5-12-8-8-8-4-8 2 0 12 0 12S8 2 8-4C8-8 5-12 0-12ZM0-7A3.200 3.200 0 1 1 0-.6 3.200 3.200 0 1 1 0-7Z', w, 'fill-rule="evenodd"');
ic.aeroport = P('M0-12C1.800-12 2.400-9 2.400-6V-3L12 4V7L2.400 4V8L6 11V13L0 11.500-6 13V11L-2.400 8V4L-12 7V4L-2.400-3V-6C-2.400-9-1.800-12 0-12Z', w);
ic.equipage = P('M-9-6L0-11 9-6 7-2H-7Z', w) + P('M-6-1H6A6 6 0 0 1-6-1Z', w) + P('M-11 12C-11 7-6 6 0 6S11 7 11 12Z', w);
ic.stats = R(-10, 1, 5, 10, w, 1.500) + R(-2.500, -5, 5, 16, w, 1.500) + R(5, -11, 5, 22, w, 1.500);
ic.eclair = P('M3-12L-8 2H-1L-3 12 8-3H1Z', w);
ic.cadenas = L('M-5-2V-6A5 5 0 0 1 5-6V-2', w, 3) + R(-9, -3, 18, 14, w, 3);
ic.walk = [-9, -1, 7].map(x => P(`M${x - 3}-8L${x + 4} 0 ${x - 3} 8H${x - 6.500}L${x} 0 ${x - 6.500}-8Z`, w)).join('');
ic.desk_speed = C(0, 0, 10, 'none', `stroke="${w}" stroke-width="3.200"`) + L('M0-5V0L4 3', w, 2.800);
ic.desks = R(-11, 1, 22, 9, w, 2) + C(0, -5, 5, w);
ic.ticket = P('M-11-6H11V-2A2 2 0 0 0 11 2V6H-11V2A2 2 0 0 0-11-2ZM3.500-4V-1.500H5V-4ZM3.500 1.500V4H5V1.500Z', w, 'fill-rule="evenodd"');
ic.seats = P('M-7-11H0C2-11 3-10 3-8V1H7C9 1 9 2 9 3V6H-4C-7 6-8 5-8 2V-9Z', w) + R(-5, 8, 13, 3, w, 1.500);
ic.turnaround = L('M9-3A9 9 0 0 0-7-6M-9 3A9 9 0 0 0 7 6', w, 3) + P('M-11-10L-3-8-9-2ZM11 10L3 8 9 2Z', w);
ic.gates = P('M-10 11V-9A2 2 0 0 1-8-11H8A2 2 0 0 1 10-9V11H6V-7H-6V11Z', w) + P('M-4 11V-5L4-3V11Z', w);
ic.shuttle = P('M-9-9H9A2 2 0 0 1 11-7V6A2 2 0 0 1 9 8H-9A2 2 0 0 1-11 6V-7A2 2 0 0 1-9-9ZM-8-6V0H-1V-6ZM1-6V0H8V-6Z', w, 'fill-rule="evenodd"') + C(-6, 8.500, 3, w) + C(6, 8.500, 3, w);
ic.arr_bays = P('M-10-11H10V-7H-10ZM0 11L-8 2H-3V-5H3V2H8Z', w); ic.dep_bays = P('M-10 7H10V11H-10ZM0-11L8-2H3V5H-3V-2H-8Z', w);
ic.shop_chance = P('M-10-10H10L12-3A3 3 0 0 1 6-2 3 3 0 0 1 0-2 3 3 0 0 1-6-2 3 3 0 0 1-12-3ZM-9 2H9V11H3V4H-2V11H-9Z', w);
ic.shop_spend = P('M-12-10H-8L-6-6H11L8 3H-4L-3 5H8V7H-5L-9-8H-12Z', w) + C(-3, 10, 2, w) + C(6, 10, 2, w);
ic.checkin = ic.desks; ic.security = P('M0-12L10-8V-1C10 6 5 10 0 12-5 10-10 6-10-1V-8ZM-5-1L-1 4 6-4 4-6-1 0-3-3Z', w, 'fill-rule="evenodd"');
ic.passport = P('M-7-12H7A2 2 0 0 1 9-10V10A2 2 0 0 1 7 12H-7A2 2 0 0 1-9 10V-10A2 2 0 0 1-7-12ZM0-8A5 5 0 1 0 0 2 5 5 0 1 0 0-8ZM-5 5V7H5V5Z', w, 'fill-rule="evenodd"') + C(0, -3, 2.500, w);
ic.hall = ic.seats; ic.plant = P('M-6 3H6L4 12H-4Z', w) + P('M0 2C-9 2-10-6-9-9-3-9 0-4 0 0 0-6 3-11 9-11 10-3 6 2 0 2Z', w); ic.shop = ic.shop_chance;
ic.couronne = P('M-11-6L-5-1 0-9 5-1 11-6 9 7H-9Z', w); ic.alerte = R(-2.200, -10, 4.400, 13, w, 2) + C(0, 8, 2.700, w); ic.valise = P('M-4-7V-10H4V-7H9A2 2 0 0 1 11-5V8A2 2 0 0 1 9 10H-9A2 2 0 0 1-11 8V-5A2 2 0 0 1-9-7ZM-2-7H2V-8.500H-2ZM-11 0V2H11V0Z', w, 'fill-rule="evenodd"');
ic.coffre = R(-11, -9, 22, 19, '#8a5530', 3) + R(-11, -9, 22, 8, '#b5784a', 3) + R(-11, -2, 22, 2.500, '#f2c14e') + R(-3, -4, 6, 7, '#f2c14e', 1.500) + C(0, 0, 1.300, '#8a5530');
for (const k in ic) add('ic_' + k, 28, 28, 14, 14, ic[k], 4);
[['chief', '#ff7a59', 0, 1], ['ramp', '#1fb5a8', 2, 2], ['host', '#9a6bf2', 3, 1]].forEach(([n, c, k, t]) => {
  let g = C(0, 0, 32, c) + C(0, 0, 32, '#fff', 'opacity=".14"') + `<clipPath id="q${n}"><circle r="32"/></clipPath><g clip-path="url(#q${n})">` + (n != 'ramp' ? R(-17, -18, 34, 34, HR[k], 15) : '') + P('M-24 36C-24 16-12 13 0 13S24 16 24 36Z', n == 'ramp' ? '#f2b632' : '#23344c') + P('M-6 12H6L0 24Z', '#fff') + (n == 'ramp' ? R(-16, 20, 6, 14, '#fff6c4') + R(10, 20, 6, 14, '#fff6c4') : P('M-2 15H2L3 26 0 30-3 26Z', c)) + R(-5, 5, 10, 11, SK[k], 4) + C(0, -4, 14, SK[k]) + P('M-14.500-4A14.500 14.500 0 0 1 14.500-4C8-10-4-11-14.500-4Z', HR[k]);
  g += C(-5, -2, 1.700, '#2a1d15') + C(5, -2, 1.700, '#2a1d15') + L('M-4 4Q0 7 4 4', '#2a1d15', 1.600);
  if (n == 'chief') g += P('M-15-9A15 13 0 0 1 15-9Z', '#23344c') + R(-17, -11, 34, 4, '#16243a', 2) + C(0, -15, 2.600, '#f2c14e');
  if (n == 'ramp') g += P('M-15-8A15 14 0 0 1 15-8Z', '#fff') + R(-17, -9.500, 34, 3.500, '#d9e0e8', 1.700) + R(-19, -8, 6, 11, '#ff7a59', 3) + R(13, -8, 6, 11, '#ff7a59', 3);
  add('equipe_' + n, 66, 66, 33, 33, g + '</g>', 3);
});
[['#1fb5a8', 'ouvert'], ['#94a1b5', 'ferme'], ['#ff7a59', 'ici']].forEach(([c, n]) => add('repere_' + n, 60, 70, 30, 34, E(2, 28, 14, 4, '#1d3a4a', SH) + P('M0 30L-13 16H13Z', '#fff') + C(0, 0, 25, '#fff') + C(0, 1.500, 20.500, '#000', 'opacity=".12"') + C(0, 0, 20.500, c) + E(0, -9, 14, 8, '#fff', 'opacity=".14"') + G(n == 'ferme' ? 'scale(1.050)' : 'scale(1.150)', n == 'ferme' ? ic.cadenas : ic.aeroport), 3));

// ---- Sols en mosaïque : [taille, svg] ----------------------------------------
const T = {
  lyon: [28, R(0, 0, 28, 28, '#efe3d0') + R(.7, .7, 26.600, 26.600, '#f8f0e2', 2) + [[6, 7], [19, 5], [13, 15], [23, 18], [5, 21], [17, 24]].map((q, i) => R(q[0], q[1], 2.400, 1.600, ['#e8c9b0', '#d9d2c2', '#efd9a8'][i % 3], .8)).join('')],
  lisbonne: [28, R(0, 0, 28, 28, '#dfeaf2') + R(.7, .7, 26.600, 26.600, '#f1f7fb', 1.500) + P('M14 8Q15 13 20 14 15 15 14 20 13 15 8 14 13 13 14 8Z', '#c3dbee') + [[0, 0], [28, 0], [0, 28], [28, 28]].map(q => C(q[0], q[1], 4, '#cfe2f1')).join('')],
  marrakech: [28, R(0, 0, 28, 28, '#f3e0c4') + R(1, 1, 26, 26, '#fbefdd', 2) + P('M14 9L19 14 14 19 9 14Z', '#f3dfc3')],
  montreal: [32, R(0, 0, 32, 32, '#e3e8ed') + R(.6, .6, 30.800, 14.800, '#f3f6f8', 1.500) + R(-15.400, 16.600, 30.800, 14.800, '#eef2f5', 1.500) + R(16.600, 16.600, 30.800, 14.800, '#f5f7f9', 1.500)],
  seoul: [36, R(0, 0, 36, 36, '#e2ddf0') + R(.7, .7, 34.600, 34.600, '#f5f3fb', 3) + R(6, 6, 24, 24, '#efebf8', 3)],
  sydney: [32, R(0, 0, 32, 32, '#f8f3e4') + L('M0 8Q8 3 16 8T32 8M0 24Q8 19 16 24T32 24', '#f2ead3', 2)],
  bois: [48, R(0, 0, 48, 48, '#d9a878') + [0, 1, 2, 3, 4, 5].map(i => R(0, i * 8, 48, 7.200, ['#dcae80', '#d6a472', '#dfb287'][i % 3]) + R((i * 19) % 48, i * 8, 1, 7.200, '#bd8a5a')).join('')],
  moquette: [20, R(0, 0, 20, 20, '#f0f0f0') + C(5, 5, 1.900, '#fff') + C(15, 15, 1.900, '#fff')],
  sable: [40, R(0, 0, 40, 40, '#f4dcb6') + R(.5, .5, 19, 19, '#f8e4c4', 1) + R(20.500, 20.500, 19, 19, '#f8e4c4', 1)],
  mousse: [36, R(0, 0, 36, 36, '#fff') + R(0, 0, 18, 18, '#e2e2e2') + R(18, 18, 18, 18, '#e2e2e2') + C(18, 9, 2.500, '#e2e2e2') + C(18, 27, 2.500, '#fff') + C(9, 18, 2.500, '#e2e2e2') + C(27, 18, 2.500, '#fff')],
  dalle: [36, R(0, 0, 36, 36, '#dfe4ea') + R(.6, .6, 34.800, 34.800, '#f4f6f9', 2)],
  herbe: [64, R(0, 0, 64, 64, '#8ecb8d') + [[8, 10], [30, 6], [50, 18], [18, 30], [42, 38], [10, 50], [56, 54], [30, 56]].map(q => L(`M${q[0]} ${q[1]}l-2-4M${q[0]} ${q[1]}l1.500-5M${q[0]} ${q[1]}l4-3`, '#76b878', 1.400)).join('')],
  trottoir: [42, R(0, 0, 42, 42, '#d9d3c8') + L('M0 0V42M21 0V42M0 21H42', '#c5bdaf', 1.200)],
  beton: [96, R(0, 0, 96, 96, '#6f7e94') + L('M0 0H96M0 0V96', '#64738a', 2) + [[12, 20, 30], [50, 52, 24], [20, 76, 40], [64, 12, 18]].map(q => R(q[0], q[1], q[2], 1.500, '#8492a7', .7)).join('')],
};

// ---- Carte des lignes ----------------------------------------------------------
let seed = 11; const rnd = () => (seed = seed * 16807 % 2147483647) / 2147483647;
function blob(cx, cy, r, n = 11, j = .28) {
  const p = []; for (let i = 0; i < n; i++) { const a = i / n * Math.PI * 2, q = r * (1 - j / 2 + rnd() * j); p.push([cx + Math.cos(a) * q * 1.120, cy + Math.sin(a) * q]); }
  let d = ''; for (let i = 0; i < n; i++) { const a = p[i], b = p[(i + 1) % n], m = [(a[0] + b[0]) / 2, (a[1] + b[1]) / 2]; d += i ? `Q${a[0].toFixed(1)} ${a[1].toFixed(1)} ${m[0].toFixed(1)} ${m[1].toFixed(1)}` : `M${m[0].toFixed(1)} ${m[1].toFixed(1)}`; if (i == n - 1) d += `Q${p[0][0].toFixed(1)} ${p[0][1].toFixed(1)} ${((p[0][0] + p[1][0]) / 2).toFixed(1)} ${((p[0][1] + p[1][1]) / 2).toFixed(1)}`; }
  return d + 'Z';
}
function carte() {
  const MW = 720, MH = 870; let s = `<linearGradient id="mer" x1="0" x2="0" y1="0" y2="1"><stop offset="0" stop-color="#9fdcea"/><stop offset="1" stop-color="#7cc6df"/></linearGradient>` + R(0, 0, MW, MH, 'url(#mer)');
  const A = [[.42, .20, 'arbre'], [.16, .40, 'palmier'], [.40, .60, 'palmier'], [.16, .84, 'sapin'], [.74, .74, 'arbre'], [.80, .34, 'palmier']].map(a => [24 + a[0] * (MW - 48), 24 + a[1] * (MH - 48), a[2]]);
  const isl = A.map((a, i) => ({ x: a[0], y: a[1] + 8, r: 104 + (i % 3) * 8, t: a[2] })).concat([{ x: 690, y: 30, r: 90, t: 'arbre' }, { x: 40, y: 60, r: 74, t: 'sapin' }, { x: 540, y: 520, r: 46, t: 'palmier' }, { x: 372, y: 800, r: 50, t: 'sapin' }]);
  const land = isl.map(q => blob(q.x, q.y, q.r));
  land.forEach(d => s += P(d, '#c9eef5', 'stroke="#c9eef5" stroke-width="34" stroke-linejoin="round" opacity=".55"'));
  land.forEach(d => s += G('translate(0 9)', P(d, '#5b9fb8', 'opacity=".55"')));
  land.forEach(d => s += P(d, '#f3dfae', 'stroke="#f3dfae" stroke-width="12" stroke-linejoin="round"') + P(d, '#a9d99a'));
  isl.forEach(q => { s += P(blob(q.x - q.r * .2, q.y - q.r * .15, q.r * .5), '#bfe5ae'); });
  const tr = Object.fromEntries(S.filter(q => ['arbre', 'palmier', 'sapin'].includes(q.n)).map(q => [q.n, q.svg]));
  isl.forEach((q, i) => { [[-.62, -.34], [.58, -.42], [-.44, -.66], [.70, .20], [.20, -.74]].forEach((o, k) => { if (i < 6 || k < 3) s += G(`translate(${q.x + o[0] * q.r} ${q.y + o[1] * q.r}) scale(${(.46 + (k % 3) * .08)})`, tr[q.t]); }); });
  for (let i = 0; i < 46; i++) { const x = rnd() * MW, y = rnd() * MH; if (isl.every(q => Math.hypot(q.x - x, q.y - y) > q.r + 34)) s += L(`M${x} ${y}q5-5 10 0q5-5 10 0`, '#fff', 2.200, 'opacity=".6"'); }
  [[300, 330, 1], [600, 170, .8], [90, 560, .7], [560, 410, .6]].forEach(q => { const c = E(0, 0, 34, 11, '#fff') + C(-12, -8, 13, '#fff') + C(8, -10, 16, '#fff'); s += G(`translate(${q[0] + 14} ${q[1] + 30}) scale(${q[2]})`, `<g opacity=".10">${c.replace(/#fff/g, '#123')}</g>`) + G(`translate(${q[0]} ${q[1]}) scale(${q[2]})`, `<g opacity=".82">${c}</g>`); });
  return [MW, MH, s];
}

(async () => {
  const b = await chromium.launch();
  const shot = async (w, h, svg, path) => {
    const p = await b.newPage({ viewport: { width: Math.ceil(w), height: Math.ceil(h) } });
    await p.setContent(`<style>body{margin:0;background:transparent}svg{display:block}</style><svg xmlns="http://www.w3.org/2000/svg" width="${w}" height="${h}" viewBox="0 0 ${w} ${h}">${defs}${svg}</svg>`);
    await p.screenshot({ path, omitBackground: true }); await p.close();
  };
  // Rangement par étagères, 6 px de marge entre les images.
  const PAD = 6, AW = 2048; let x = PAD, y = PAD, row = 0, body = '', gd = '';
  const px = s => [Math.ceil(s.w * s.k), Math.ceil(s.h * s.k)];
  S.sort((a, c) => px(c)[1] - px(a)[1] || (a.n < c.n ? -1 : 1));
  for (const s of S) {
    const [w, h] = px(s); if (x + w + PAD > AW) { x = PAD; y += row + PAD; row = 0; }
    body += `<svg x="${x}" y="${y}" width="${w}" height="${h}" viewBox="0 0 ${w} ${h}"><g transform="scale(${s.k}) translate(${s.ox} ${s.oy})">${s.svg}</g></svg>`;
    gd += `\t"${s.n}": [Rect2(${x}, ${y}, ${w}, ${h}), Vector2(${s.ox}, ${s.oy}), ${s.k}],\n`;
    x += w + PAD; row = Math.max(row, h);
  }
  const AH = Math.ceil((y + row + PAD) / 4) * 4; if (AH > 4096) throw new Error('atlas trop grand ' + AH);
  await shot(AW, AH, body, 'assets/atlas.png');
  for (const k in T) await shot(T[k][0] * 3, T[k][0] * 3, G('scale(3)', T[k][1]), `assets/sols/${k}.png`);
  const [mw, mh, ms] = carte(); await shot(mw * 2, mh * 2, G('scale(2)', ms), 'assets/carte.png');
  fs.writeFileSync('scripts/art_atlas.gd', `class_name ArtAtlas\nextends RefCounted\n## Fichier généré par tools/art/gen_art.js : ne pas modifier à la main.\n## nom -> [zone dans assets/atlas.png, pivot en pixels du jeu, échelle de l'image]\n\nconst SPRITES := {\n${gd}}\n`);
  console.log('atlas', AW, AH, S.length, 'images');
  await b.close();
})();
