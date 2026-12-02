"""Link the native A53 firmware and verify memory placement against its ELF."""
import json
import hashlib
from pathlib import Path
import re
import subprocess

HERE = Path(__file__).resolve().parent
args = [arg.replace('@RUNNER@', str(HERE))
        for arg in json.loads((HERE / 'build_command.json').read_text())]
subprocess.run(args, cwd=HERE, check=True)
nm = Path(args[0]).with_name('aarch64-none-elf-nm')
lines = subprocess.check_output([nm, '-nS', str(HERE / 'network_loader.elf')], text=True)
symbols = {parts[3]: (int(parts[0], 16), int(parts[1], 16))
           for line in lines.splitlines() if len(parts := line.split()) == 4}
ranges = []
for name, size in [('runner_input', 65536), ('runner_tokens', 65536), ('runner_logits', 65536),
                   ('runner_times', 131072)]:
    address, actual = symbols[name]
    if actual != size or address < 0x100000 or address + size > 0x8000000:
        raise RuntimeError(f'Unexpected DDR placement for {name}')
    ranges.append((address, address + size))
ranges.sort()
if any(end > start for (_, end), (start, _) in zip(ranges, ranges[1:])):
    raise RuntimeError('DDR sections overlap')
address, size = symbols['native_small_parameters']
if size != 18 * 2 * 2 * 8 * 4 or not (0xfffc0000 <= address and address + size <= 0xfffe0000):
    raise RuntimeError('Small parameter cache outside OCM or wrong size')
if not 0xfffc0000 <= symbols['main'][0] < 0xfffe0000:
    raise RuntimeError('Firmware outside OCM')
elf = HERE / 'network_loader.elf'
elf_hash = hashlib.sha256(elf.read_bytes()).hexdigest()
template = (HERE / 'server_base.tcl').read_text()
template = template.replace('0x51333533', '0x51333563')
template = template.replace('set out /home/monkey/qwen35_z19_nov20/model_native16/server33_out',
                            'set out [file join [file dirname [info script]] server_out]')
template = template.replace('/home/monkey/qwen35_z19_nov20/model_native16/runner_030/network_loader.elf',
                            '[file join [file dirname [info script]] network_loader.elf]')
template = template.replace('274f773bd760b6019c0b2e4e36ed8ab68a083bd7f2511917df69004aaf8f1fbd', elf_hash)
template = template.replace('select_z19 PSU\nif {[read32 0x500000004]',
                            'select_z19 PSU\nif {[read32 0xfd070000]!=0x81040410} {error "Expected qualified x64 DDR"}\nif {[read32 0x500000004]')
for label, name in [('phase','runner_phase'), ('position','runner_position'), ('layer','runner_layer_index'),
                    ('error','runner_error'), ('active','runner_active')]:
    template, count = re.subn(r'\b'+label+r' 0x[0-9a-f]+', f'{label} 0x{symbols[name][0]:x}', template)
    if count != 1:
        raise ValueError('Unexpected runner symbol list')
(HERE / 'server.tcl').write_text(template)
print('QWEN_16K_A53_ELF_PASS', ranges)
