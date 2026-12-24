import bcrypt from 'bcryptjs';

const password = process.argv[2];
const roundsArg = Number(process.argv[3] ?? '10');
const rounds = Number.isInteger(roundsArg) && roundsArg >= 10 && roundsArg <= 14 ? roundsArg : 10;

if (!password) {
  console.error('Penggunaan: npm run hash-password -- <PASSWORD_KUAT> [ROUNDS>=10]');
  process.exit(1);
}

const hash = await bcrypt.hash(password, rounds);
console.log(hash);
