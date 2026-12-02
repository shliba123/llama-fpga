"""Plot measured position dependence and the 64-position full-platform RTL profiles."""
from pathlib import Path
import json

import matplotlib.pyplot as plt
from matplotlib import font_manager
import numpy as np

from analyze_board import BOARD, decoded, intervals, load

here = Path(__file__).resolve().parent
for family in ('Noto Sans CJK SC', 'STHeiti', 'Arial Unicode MS'):
    try:
        font_manager.findfont(family, fallback_to_default=False)
    except ValueError:
        continue
    plt.rcParams['font.sans-serif'] = [family]
    break
plt.rcParams.update({'axes.spines.top': False, 'axes.spines.right': False, 'axes.unicode_minus': False,
                     'font.size': 10, 'axes.titlelocation': 'left'})
fig, axes = plt.subplots(1, 2, figsize=(10.2, 3.95), layout='constrained',
                         gridspec_kw={'width_ratios': [1.16, 1]})
ax = axes[0]
samples = [list(map(int, line.split()[1:])) for line in (BOARD/'prefill_progress.log').read_text().splitlines()
           if line.startswith('PREFILL_SAMPLE ')]
times, _, positions, _, _, _ = np.asarray(samples).T
ax.plot((positions[1:] + positions[:-1]) / 2, np.diff(times) / np.diff(positions),
        color='0.22', lw=1.4, label='预填充，相邻采样区间平均')
for i, name in enumerate(('power', 'stock', 'area')):
    pos, elapsed = decoded('think_' + name + '_16k')
    ax.scatter(pos[::8], elapsed[::8]*1000, color='0.55', marker='.', s=10,
               label='解码，每 8 个间隔取 1 个' if i == 0 else None)
ax.set(title='旧镜像的实板耗时', xlabel='已处理的上下文位置', ylabel='每步耗时（ms）',
       xlim=(-250, 16800), ylim=(0, 1080), xticks=[0, 4096, 8192, 12288, 16384])
ax.legend(loc='upper left', frameon=False, fontsize=9)
ax.grid(axis='y', color='0.89', linewidth=.6)
ax = axes[1]
stages = ['linear_attention','mlp','vocabulary_head','full_attention','control_norm']
labels = ['线性注意力','MLP','词表输出','全注意力','控制和归一化等']
colors = ['0.23','0.46','0.64','0.82','0.93']
left = np.zeros(3)
records = [json.loads((here / f'profile_{variant}_63.json').read_text())['records'][0]['stages']
           for variant in ('original','candidate','state')]
for stage, label, color in zip(stages, labels, colors):
    widths = np.array([r[stage]['cycles'] / 200_000 for r in records])
    ax.barh([0,1,2], widths, left=left, color=color, edgecolor='white', lw=.5, height=.48, label=label)
    left += widths
for y, value in enumerate(left):
    ax.text(value+1, y, f'{value:.1f}', va='center', color='0.15', fontsize=9)
ax.set(title='第 64 个位置的整机 RTL 仿真', xlabel='每步耗时（ms）', yticks=[0,1,2],
       yticklabels=['原版','K/V 双缓冲','再加状态并发读'], xlim=(0,116), ylim=(3.3,-.6))
ax.legend(loc='lower left', ncols=2, frameon=False, fontsize=9, columnspacing=.9, handlelength=1.3)
fig.savefig(here / 'timings.png', dpi=175, facecolor='white')


def plot_board():
    physical = here / 'physical'
    if not (physical/'state/prefill_16384.json').is_file():
        return
    fig, (decode, prefill) = plt.subplots(1, 2, figsize=(10.3, 3.8), layout='constrained')
    variants = [
        (BOARD, '原镜像', '0.18', '-', 'o'),
        (physical/'candidate', 'K/V 双缓冲', '0.45', '--', '^'),
        (physical/'state', '再加状态并发读', '0.18', ':', 's'),
    ]
    for folder, label, color, style, marker in variants:
        # Pool measured adjacent-token intervals within each 50-position bin.
        traces = [intervals(load(folder / f'think_{case}_16k.json')) for case in ('power', 'stock', 'area')]
        positions = np.concatenate([p for p, _ in traces])
        milliseconds = 1000 * np.concatenate([t for _, t in traces])
        bins = positions // 50
        points = np.array([(positions[bins == b].mean(), milliseconds[bins == b].mean())
                           for b in np.unique(bins)])
        decode.plot(*points.T, color=color, ls=style, marker=marker, ms=3.4, markevery=4,
                    mfc='white', mew=.8, lw=1.5, label=label)
        if (folder/'prefill_progress.log').is_file():
            samples = [list(map(int, line.split()[1:])) for line in (folder/'prefill_progress.log').read_text().splitlines()
                       if line.startswith('PREFILL_SAMPLE ')]
            clock, active, position, _, _, error = np.array(samples).T
            assert np.all(active == 1) and np.all(error == 0) and np.all(np.diff(position) > 0)
            midpoint = (position[:-1] + position[1:]) / 2
            prefill.plot(midpoint, np.diff(clock) / np.diff(position), color=color, ls=style,
                         marker=marker, ms=3.4, mfc='white', mew=.8, markevery=10, lw=1.6, label=label)
    decode.set(title='三道推理题的实板解码', xlabel='已处理的上下文位置', ylabel='每个输出 token 耗时（ms）',
               xlim=(0,1620), xticks=[0,400,800,1200,1600], ylim=(115,240))
    prefill.set(title='16,384 个输入的实板预填充', xlabel='已处理的上下文位置', ylabel='每个输入 token 耗时（ms）',
                xlim=(0,16600), xticks=[0,4096,8192,12288,16384], ylim=(0,1100))
    for ax in (decode, prefill):
        ax.legend(loc='upper left', frameon=False, fontsize=9)
        ax.grid(axis='y', color='0.89', linewidth=.6)
    fig.savefig(here/'board_timings.png', dpi=175, facecolor='white')


plot_board()
