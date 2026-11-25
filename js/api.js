/* api.js - TechSaber+
   Ligação do site com a API (que guarda tudo no banco SQL Server).
   Se a API estiver desligada (ex.: site aberto pelo GitHub Pages sem a API rodando),
   o site continua funcionando no modo demonstração, com os dados do navegador. */

(function () {
    if (window.TechSaberAPI) return;

    /* Endereço da API. Para trocar sem mexer no código:
       localStorage.setItem("apiUrl", "http://outro-endereco") */
    let BASE = "http://localhost:5133";
    try { BASE = localStorage.getItem("apiUrl") || BASE; } catch (e) { /* sem storage */ }

    /* Chama a API. Se ela não responder, o erro vem com offline = true */
    async function chamar(metodo, caminho, corpo) {
        let resposta;
        try {
            resposta = await fetch(BASE + caminho, {
                method: metodo,
                headers: corpo ? { "Content-Type": "application/json" } : {},
                body: corpo ? JSON.stringify(corpo) : undefined,
                signal: AbortSignal.timeout ? AbortSignal.timeout(5000) : undefined
            });
        } catch (e) {
            const erro = new Error("A API não respondeu.");
            erro.offline = true;
            throw erro;
        }

        let dados = null;
        try { dados = await resposta.json(); } catch (e) { /* resposta sem corpo */ }

        if (!resposta.ok) {
            const erro = new Error((dados && dados.mensagem) || "Erro " + resposta.status);
            erro.status = resposta.status;
            // 503 = API ligada, mas o banco não: o site usa o modo demonstração
            erro.offline = resposta.status === 503;
            throw erro;
        }
        return dados;
    }

    /* Usuário logado (guardado no navegador depois do login) */
    function usuario() {
        try { return JSON.parse(localStorage.getItem("usuario") || "null"); }
        catch (e) { return null; }
    }

    function salvarUsuario(dados) {
        try { localStorage.setItem("usuario", JSON.stringify(dados)); } catch (e) { /* ignora */ }
    }

    function sair() {
        try { localStorage.removeItem("usuario"); } catch (e) { /* ignora */ }
    }

    /* Pontos de XP de cada etapa da trilha (ordem 1 a 5), iguais aos do site */
    const PONTOS_ETAPA = { 1: 0, 2: 0, 3: 100, 4: 100, 5: 50 };

    /* Sincroniza a trilha do aluno entre o navegador e o banco:
       - o que o aluno fez no navegador sobe para o banco;
       - o que está no banco (feito em outro navegador) desce para o navegador. */
    async function sincronizarAluno() {
        const u = usuario();
        if (!u || u.perfil !== "aluno" || u.demo) return false;

        let mudou = false;
        try {
            const doBanco = await chamar("GET", `/api/alunos/${u.id}/progresso`);
            const noBanco = {};
            (doBanco || []).forEach((l) => { noBanco[l.curso] = l.etapas_concluidas; });

            const cursos = new Set(Object.keys(noBanco));
            Object.keys(localStorage)
                .filter((k) => k.startsWith("progresso-"))
                .forEach((k) => cursos.add(k.replace("progresso-", "")));

            for (const curso of cursos) {
                const concluido = localStorage.getItem(`concluido-${curso}`) === "true";
                const local = concluido ? 5 : parseInt(localStorage.getItem(`progresso-${curso}`) || "0", 10);
                const banco = noBanco[curso] || 0;

                // sobe as etapas que só o navegador tem
                for (let ordem = banco + 1; ordem <= local; ordem++) {
                    await chamar("POST", `/api/alunos/${u.id}/etapas`,
                        { curso, ordem, pontos: PONTOS_ETAPA[ordem] || 0, nota: null });
                }

                // desce as etapas que só o banco tem
                if (banco > local) {
                    localStorage.setItem(`progresso-${curso}`, String(banco));
                    if (banco >= 5) localStorage.setItem(`concluido-${curso}`, "true");
                    mudou = true;
                }
            }
        } catch (e) {
            return false; // API desligada: segue no modo demonstração
        }
        return mudou;
    }

    window.TechSaberAPI = { chamar, usuario, salvarUsuario, sair, sincronizarAluno, base: () => BASE };
})();
