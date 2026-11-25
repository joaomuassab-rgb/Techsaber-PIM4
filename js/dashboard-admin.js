/* dashboard-admin.js
   Painel do administrador, ligado ao banco pela API:
   - desempenho e frequência POR ALUNO (não existe turma);
   - só o admin cadastra professores; os alunos se cadastram sozinhos;
   - ninguém é apagado: o admin só desativa ou ativa o acesso;
   - editar muda nome e e-mail, nunca o perfil.
   Sem a API, o painel funciona em modo demonstração (os dados abaixo). */

document.addEventListener('DOMContentLoaded', () => {

    /* ---------- DADOS DE DEMONSTRAÇÃO (usados só sem a API) ---------- */
    let proximoIdDemo = 100;
    const DEMO = {
        professor: [
            { id: 1, nome: 'Ana Lima',       email: 'ana@techsaber.com',      status: 'ativo' },
            { id: 2, nome: 'Carlos Mendes',  email: 'carlos@techsaber.com',   status: 'ativo' },
            { id: 3, nome: 'Fernanda Costa', email: 'fernanda@techsaber.com', status: 'inativo' },
            { id: 4, nome: 'Juliana Rocha',  email: 'juliana@techsaber.com',  status: 'ativo' }
        ],
        aluno: [
            { id: 1, nome: 'Bruno Alves',    email: 'bruno@email.com',   status: 'ativo' },
            { id: 2, nome: 'Camila Torres',  email: 'camila@email.com',  status: 'ativo' },
            { id: 3, nome: 'Diego Martins',  email: 'diego@email.com',   status: 'inativo' },
            { id: 4, nome: 'Eloá Ferreira',  email: 'eloa@email.com',    status: 'ativo' },
            { id: 5, nome: 'Felipe Castro',  email: 'felipe@email.com',  status: 'ativo' }
        ],
        desempenho: [
            { nome: 'Bruno Alves',   frequencia_percentual: 82, atividades_concluidas: 9,  atividades_dos_cursos: 10 },
            { nome: 'Camila Torres', frequencia_percentual: 67, atividades_concluidas: 3,  atividades_dos_cursos: 5 },
            { nome: 'Diego Martins', frequencia_percentual: 20, atividades_concluidas: 1,  atividades_dos_cursos: 5 },
            { nome: 'Eloá Ferreira', frequencia_percentual: 74, atividades_concluidas: 8,  atividades_dos_cursos: 10 },
            { nome: 'Felipe Castro', frequencia_percentual: 55, atividades_concluidas: 2,  atividades_dos_cursos: 5 }
        ]
    };

    let modoDemo = false;
    const dados = { professor: [], aluno: [] };

    /* ---------- 1. ABAS ---------- */
    const abas    = document.querySelectorAll('.aba-btn');
    const paineis = document.querySelectorAll('.aba-painel');

    function ativarAba(alvo) {
        abas.forEach(aba => aba.setAttribute('aria-selected', aba.dataset.tab === alvo ? 'true' : 'false'));
        paineis.forEach(painel => painel.classList.toggle('active', painel.id === alvo));
    }
    abas.forEach(aba => aba.addEventListener('click', () => ativarAba(aba.dataset.tab)));
    ativarAba('aba-visao-geral');

    /* ---------- 2. CARREGAR DADOS ---------- */
    async function carregar() {
        try {
            const [profs, alunos, desempenho] = await Promise.all([
                TechSaberAPI.chamar('GET', '/api/admin/usuarios/professor'),
                TechSaberAPI.chamar('GET', '/api/admin/usuarios/aluno'),
                TechSaberAPI.chamar('GET', '/api/admin/desempenho')
            ]);
            modoDemo = false;
            dados.professor = profs;
            dados.aluno = alunos;
            desenharDesempenho(desempenho);
        } catch (e) {
            modoDemo = true;
            dados.professor = DEMO.professor.map(p => ({ ...p }));
            dados.aluno = DEMO.aluno.map(a => ({ ...a }));
            desenharDesempenho(DEMO.desempenho);

            const aviso = document.getElementById('aviso-modo');
            aviso.textContent = 'Modo demonstração: a API não está ligada, então as mudanças não são salvas no banco.';
            aviso.hidden = false;
        }
        desenharTabela('professor');
        desenharTabela('aluno');
    }

    /* ---------- 3. DESEMPENHO E FREQUÊNCIA POR ALUNO ---------- */
    function desenharDesempenho(linhas) {
        const listaFreq = document.getElementById('lista-frequencia');
        const listaDes  = document.getElementById('lista-desempenho');
        listaFreq.innerHTML = '';
        listaDes.innerHTML  = '';

        if (!linhas || linhas.length === 0) {
            listaFreq.innerHTML = '<li>Nenhum aluno cadastrado ainda.</li>';
            listaDes.innerHTML  = '<li>Nenhum aluno cadastrado ainda.</li>';
            return;
        }

        linhas.forEach(l => {
            const freq = Math.round(Number(l.frequencia_percentual) || 0);
            const total = Number(l.atividades_dos_cursos) || 0;
            const desemp = total > 0 ? Math.round(100 * Number(l.atividades_concluidas) / total) : 0;

            listaFreq.appendChild(criarBarra(l.nome, freq, 'azul'));
            listaDes.appendChild(criarBarra(l.nome, desemp, 'rosa'));
        });

        // as barras enchem de forma animada
        setTimeout(() => {
            document.querySelectorAll('.barra__preench').forEach(b => { b.style.width = b.dataset.valor + '%'; });
        }, 150);
    }

    function criarBarra(nome, valor, cor) {
        const li = document.createElement('li');
        li.innerHTML =
            '<div class="barra-rotulo"><span></span><output></output></div>' +
            `<div class="barra"><span class="barra__preench barra__preench--${cor}" data-valor="${Math.min(valor, 100)}"></span></div>`;
        li.querySelector('.barra-rotulo span').textContent = nome;
        li.querySelector('output').textContent = valor + '%';
        return li;
    }

    /* ---------- 4. TABELAS DE PROFESSORES E ALUNOS ---------- */
    function desenharTabela(perfil) {
        const tbody = document.getElementById(perfil === 'professor' ? 'tabela-professores' : 'tabela-alunos');
        tbody.innerHTML = '';

        dados[perfil].forEach(u => {
            const tr = document.createElement('tr');
            tr.dataset.id = u.id;
            const ativo = u.status === 'ativo';

            tr.innerHTML =
                '<td></td><td></td>' +
                `<td><span class="status status--${ativo ? 'ativo' : 'inativo'}">${ativo ? 'Ativo' : 'Inativo'}</span></td>` +
                '<td class="acoes">' +
                    '<button class="btn-acao btn-acao--editar">Editar</button>' +
                    (ativo
                        ? '<button class="btn-acao btn-acao--remover">Desativar</button>'
                        : '<button class="btn-acao btn-acao--ativar">Ativar</button>') +
                '</td>';
            tr.cells[0].textContent = u.nome;
            tr.cells[1].textContent = u.email;
            tbody.appendChild(tr);
        });

        document.getElementById('total-professores').textContent = dados.professor.length;
        document.getElementById('total-alunos').textContent = dados.aluno.length;
    }

    function acharUsuario(perfil, id) {
        return dados[perfil].find(u => String(u.id) === String(id));
    }

    /* ---------- 5. ATIVAR / DESATIVAR (nada é apagado) ---------- */
    async function mudarStatus(perfil, id, status) {
        const u = acharUsuario(perfil, id);
        if (!u) return;

        if (status === 'inativo') {
            const ok = await confirmar(`Desativar o acesso de "${u.nome}"? Os dados continuam salvos e o acesso pode ser ativado de novo.`);
            if (!ok) return;
        }

        try {
            if (!modoDemo) {
                await TechSaberAPI.chamar('PATCH', `/api/admin/usuarios/${perfil}/${id}/status`, { status });
            }
            u.status = status;
            desenharTabela(perfil);
        } catch (e) {
            await avisar(e.message);
        }
    }

    /* ---------- 6. EDITAR (nome e e-mail; o perfil não muda) ---------- */
    const modalEditar = document.getElementById('modal-editar');
    const formEditar  = document.getElementById('form-editar');
    const editNome    = document.getElementById('edit-nome');
    const editEmail   = document.getElementById('edit-email');
    const editStatus  = document.getElementById('edit-status');
    let emEdicao = null;

    function abrirEdicao(perfil, id) {
        const u = acharUsuario(perfil, id);
        if (!u) return;
        emEdicao = { perfil, id };
        editNome.value   = u.nome;
        editEmail.value  = u.email;
        editStatus.value = u.status;
        document.getElementById('modal-editar-titulo').textContent =
            perfil === 'professor' ? 'Editar professor' : 'Editar aluno';
        modalEditar.showModal();
    }

    document.getElementById('btn-cancelar-edicao').addEventListener('click', () => {
        modalEditar.close();
        emEdicao = null;
    });

    formEditar.addEventListener('submit', async (evento) => {
        evento.preventDefault();
        if (!emEdicao) return;

        const { perfil, id } = emEdicao;
        const u = acharUsuario(perfil, id);
        const nome   = editNome.value.trim();
        const email  = editEmail.value.trim();
        const status = editStatus.value;
        if (!nome || !email) return;

        try {
            if (!modoDemo) {
                await TechSaberAPI.chamar('PUT', `/api/admin/usuarios/${perfil}/${id}`, { nome, email });
                if (status !== u.status) {
                    await TechSaberAPI.chamar('PATCH', `/api/admin/usuarios/${perfil}/${id}/status`, { status });
                }
            }
            u.nome = nome;
            u.email = email;
            u.status = status;
            desenharTabela(perfil);
            modalEditar.close();
            emEdicao = null;
        } catch (e) {
            await avisar(e.message);
        }
    });

    /* ---------- 7. CADASTRAR PROFESSOR (só o admin) ---------- */
    const modalProf = document.getElementById('modal-professor');
    const formProf  = document.getElementById('form-professor');
    const erroProf  = document.getElementById('erro-professor');

    document.getElementById('btn-adicionar-professor').addEventListener('click', () => {
        formProf.reset();
        erroProf.hidden = true;
        modalProf.showModal();
    });

    document.getElementById('btn-cancelar-professor').addEventListener('click', () => modalProf.close());

    formProf.addEventListener('submit', async (evento) => {
        evento.preventDefault();
        const nome  = document.getElementById('prof-nome').value.trim();
        const email = document.getElementById('prof-email').value.trim();
        const senha = document.getElementById('prof-senha').value;

        function erro(texto) {
            erroProf.textContent = texto;
            erroProf.hidden = false;
        }

        if (!nome || !email || !senha) return erro('Preencha nome, e-mail e senha.');
        if (!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)) return erro('Digite um e-mail válido.');
        if (senha.length < 6) return erro('A senha precisa ter pelo menos 6 caracteres.');

        try {
            let novo = { id: proximoIdDemo++, nome, email, status: 'ativo' };
            if (!modoDemo) {
                novo = await TechSaberAPI.chamar('POST', '/api/admin/professores', { nome, email, senha });
            }
            dados.professor.push(novo);
            dados.professor.sort((a, b) => a.nome.localeCompare(b.nome));
            desenharTabela('professor');
            modalProf.close();
            await avisar(`Professor ${nome} cadastrado. Ele já pode entrar com o e-mail e a senha informados.`);
        } catch (e) {
            erro(e.message);
        }
    });

    /* ---------- 8. CLIQUES NAS TABELAS ---------- */
    document.querySelector('main').addEventListener('click', (evento) => {
        const botao = evento.target.closest('.btn-acao');
        if (!botao) return;

        const linha  = botao.closest('tr');
        const perfil = linha.closest('tbody').dataset.perfil;
        const id     = linha.dataset.id;

        if (botao.classList.contains('btn-acao--editar'))  abrirEdicao(perfil, id);
        if (botao.classList.contains('btn-acao--remover')) mudarStatus(perfil, id, 'inativo');
        if (botao.classList.contains('btn-acao--ativar'))  mudarStatus(perfil, id, 'ativo');
    });

    carregar();
});
