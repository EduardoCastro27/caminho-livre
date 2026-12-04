// Dá (ou tira) a permissão de administrador de uma conta pela custom claim
// `admin: true`, usada pelo portal e por firestore.rules.
//
// Uso:
//   1. Firebase Console > Configurações do projeto > Contas de serviço >
//      "Gerar nova chave privada". Guarde o arquivo FORA do repositório.
//   2. cd tool/admin && npm install
//   3. $env:GOOGLE_APPLICATION_CREDENTIALS = "C:\caminho\chave.json"
//   4. node set_admin_claim.mjs pessoa@exemplo.com        (dar)
//      node set_admin_claim.mjs pessoa@exemplo.com --remove (tirar)
//
// A pessoa precisa sair e entrar de novo para o token trazer a claim.
import { initializeApp, applicationDefault } from 'firebase-admin/app';
import { getAuth } from 'firebase-admin/auth';

const [email, flag] = process.argv.slice(2);
if (!email) {
  console.error('Informe o e-mail: node set_admin_claim.mjs pessoa@exemplo.com');
  process.exit(1);
}

initializeApp({
  credential: applicationDefault(),
  projectId: 'caminho-livre-mvp-20261120',
});

const auth = getAuth();
const user = await auth.getUserByEmail(email);
const claims = { ...(user.customClaims ?? {}) };
if (flag === '--remove') {
  delete claims.admin;
} else {
  claims.admin = true;
}
await auth.setCustomUserClaims(user.uid, claims);
console.log(
  `${flag === '--remove' ? 'Removida' : 'Concedida'} a permissão de admin para ${email} (${user.uid}).`,
);
