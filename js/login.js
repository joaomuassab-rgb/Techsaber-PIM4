// LOGIN JS - TechSaber+
// Controla a navegação entre telas e validação do login

let perfilSelecionado = ""; // guarda o perfil escolhido

/* chamada ao clicar em um card de perfil */
function escolherPerfil(perfil) {
    perfilSelecionado = perfil;

    /* esconde a tela de perfil e mostra o formulário */
    document.getElementById("tela-perfil").style.display = "none";
    document.getElementById("tela-login").style.display = "flex";
}

/* volta para a tela de escolha de perfil */
function voltarPerfil() {
    document.getElementById("tela-login").style.display = "none";
    document.getElementById("tela-perfil").style.display = "block";

    /* limpa mensagens e campos */
    document.getElementById("msg-erro").style.display = "none";
    document.getElementById("msg-sucesso").style.display = "none";
    document.getElementById("login-email").value = "";
    document.getElementById("login-senha").value = "";
}

/* Login: tenta pela API (banco de dados). Se a API estiver desligada,
   usa os usuários de demonstração. */
async function fazerLogin() {
    const email = document.getElementById("login-email").value.trim();
    const senha = document.getElementById("login-senha").value.trim();
    const erro = document.getElementById("msg-erro");
    const sucesso = document.getElementById("msg-sucesso");

    /* esconde mensagens anteriores */
    erro.style.display = "none";
    sucesso.style.display = "none";

    /* valida se os campos estão preenchidos */
    if (!email || !senha) {
        erro.textContent = "Preencha o login e a senha.";
        erro.style.display = "block";
        return;
    }

    /* 1. Login pelo banco de dados */
    if (window.TechSaberAPI) {
        try {
            const u = await TechSaberAPI.chamar("POST", "/api/auth/login",
                { email, senha, perfil: perfilSelecionado });

            limparProgressoLocal();
            TechSaberAPI.salvarUsuario({ id: u.id, nome: u.nome, email: u.email, perfil: u.perfil });

            /* traz a trilha do aluno que está no banco */
            if (u.perfil === "aluno") await TechSaberAPI.sincronizarAluno();

            entrar(u.perfil);
            return;
        } catch (e) {
            if (!e.offline) {
                erro.textContent = e.message || "Email ou senha incorretos.";
                erro.style.display = "block";
                return;
            }
            /* API desligada: segue para o modo demonstração */
        }
    }

    /* 2. Modo demonstração (sem API) */
    const usuarios = {
        aluno:     { email: "aluno@techsaber.com",     senha: "aluno123", nome: "Aluno Teste" },
        professor: { email: "professor@techsaber.com", senha: "prof123",  nome: "Professor Teste" },
        admin:     { email: "admin@techsaber.com",     senha: "admin123", nome: "Administrador" }
    };

    const usuario = usuarios[perfilSelecionado];

    if (usuario && email === usuario.email && senha === usuario.senha) {
        limparProgressoLocal();

        if (window.TechSaberAPI) {
            TechSaberAPI.salvarUsuario({ id: 0, nome: usuario.nome, email, perfil: perfilSelecionado, demo: true });
        }

        if (perfilSelecionado === "aluno") {
            /* simula aluno com alguns dias de uso */
            localStorage.setItem("diasConsecutivos", "6");
            localStorage.setItem("ultimoAcesso", new Date().toDateString());

            localStorage.setItem("progresso-Front-End", "3");
            localStorage.setItem("progresso-Banco-de-Dados", "2");
            localStorage.setItem("progresso-Soft-Skills", "5");
            localStorage.setItem("concluido-Soft-Skills", "true");

            localStorage.setItem("ultimoCurso", "Front-End");
            localStorage.setItem("ultimoCursoNome", "Front End");
        }

        entrar(perfilSelecionado);
    } else {
        erro.textContent = "Email ou senha incorretos. Verifique os dados e tente novamente.";
        erro.style.display = "block";
    }
}

/* limpa o progresso de quem usou o navegador antes */
function limparProgressoLocal() {
    Object.keys(localStorage)
        .filter(k => k.startsWith('progresso-') || k.startsWith('concluido-'))
        .forEach(k => localStorage.removeItem(k));
}

/* mostra o sucesso e vai para o painel do perfil */
function entrar(perfil) {
    document.getElementById("msg-sucesso").style.display = "block";
    setTimeout(() => {
        if (perfil === "aluno")     window.location.href = "dashboard-aluno.html";
        if (perfil === "professor") window.location.href = "dashboard-professor.html";
        if (perfil === "admin")     window.location.href = "dashboard-admin.html";
    }, 1000);
}
