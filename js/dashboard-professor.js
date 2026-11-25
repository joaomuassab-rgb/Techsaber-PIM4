/* dashboard-professor.js
   Painel do professor, ligado ao banco pela API:
   - nova atividade: escolhe o CURSO e informa título e descrição (não existe turma);
   - a atividade vale para todos os alunos cadastrados no curso;
   - lista as atividades do professor, com modo de edição para remover.
   Sem a API, funciona em modo demonstração.
   Os avisos e confirmações usam as caixas do próprio site, não as do navegador. */

document.addEventListener('DOMContentLoaded', () => {

    const tabela       = document.querySelector('.activities-table tbody');
    const tabelaWrap   = document.getElementById('tabela-wrap');
    const btnEditar    = document.getElementById('btn-editar-atividades');
    const btnAbrir     = document.getElementById('btn-abrir-modal');

    const modalAdd     = document.getElementById('modal-add');
    const form         = document.getElementById('form-atividade');
    const inputTitulo  = document.getElementById('input-titulo');
    const inputCurso   = document.getElementById('input-curso');
    const inputDesc    = document.getElementById('input-desc');
    const btnCancelar  = document.getElementById('btn-cancelar-modal');

    const modalConfirmar = document.getElementById('modal-confirmar');
    const confirmarTexto = document.getElementById('confirmar-texto');
    const btnSimConfirm  = document.getElementById('btn-sim-confirmar');
    const btnNaoConfirm  = document.getElementById('btn-nao-confirmar');

    const modalAviso     = document.getElementById('modal-aviso');
    const avisoTexto     = document.getElementById('aviso-texto');
    const btnFecharAviso = document.getElementById('btn-fechar-aviso');

    /* ---------- DADOS DE DEMONSTRAÇÃO (usados só sem a API) ---------- */
    const CURSOS_DEMO = [
        { id_curso: 1, chave: 'Front-End',               titulo: 'Front-End' },
        { id_curso: 2, chave: 'Back-End',                titulo: 'Back-End' },
        { id_curso: 3, chave: 'Banco-de-Dados',          titulo: 'Banco de Dados' },
        { id_curso: 4, chave: 'Engenharia-de-Software',  titulo: 'Engenharia de Software' },
        { id_curso: 5, chave: 'Soft-Skills',             titulo: 'Soft Skills' },
        { id_curso: 6, chave: 'Acessibilidade-Libras',   titulo: 'Acessibilidade (Libras)' },
        { id_curso: 7, chave: 'Inteligencia-Artificial', titulo: 'Inteligência Artificial' }
    ];
    const ATIVIDADES_DEMO = [
        { id_conteudo: 1, titulo: 'Lista de exercícios de SQL', curso: 'Banco de Dados',          data_criacao: '2026-05-15' },
        { id_conteudo: 2, titulo: 'Sinais básicos de Libras',   curso: 'Acessibilidade (Libras)', data_criacao: '2026-05-10' },
        { id_conteudo: 3, titulo: 'HTML & CSS Básico',          curso: 'Front-End',               data_criacao: '2026-05-05' }
    ];

    const usuario = window.TechSaberAPI ? TechSaberAPI.usuario() : null;
    const idProfessor = usuario && usuario.perfil === 'professor' && !usuario.demo ? usuario.id : null;
    let modoDemo = !idProfessor;
    let cursos = [];
    let modoEdicao = false;
    let acaoPendente = null;
    let proximoIdDemo = 100;

    if (usuario && usuario.nome) {
        const saudacao = document.querySelector('.saudacao strong');
        if (saudacao) saudacao.textContent = usuario.nome;
    }

    /* ---------- CAIXAS DO SITE ---------- */

    function mostrarAviso(texto) {
        avisoTexto.textContent = texto;
        modalAviso.showModal();
    }

    function pedirConfirmacao(texto, aoConfirmar) {
        confirmarTexto.textContent = texto;
        acaoPendente = aoConfirmar;
        modalConfirmar.showModal();
    }

    btnFecharAviso.addEventListener('click', () => modalAviso.close());

    btnNaoConfirm.addEventListener('click', () => {
        acaoPendente = null;
        modalConfirmar.close();
    });

    btnSimConfirm.addEventListener('click', () => {
        if (acaoPendente) acaoPendente();
        acaoPendente = null;
        modalConfirmar.close();
    });

    function avisarModoDemo() {
        modoDemo = true;
        const aviso = document.getElementById('aviso-modo');
        aviso.textContent = 'Modo demonstração: entre pelo login com a API ligada para salvar as atividades no banco.';
        aviso.hidden = false;
    }

    /* ---------- CARREGAR CURSOS E ATIVIDADES ---------- */

    async function carregar() {
        let atividades = ATIVIDADES_DEMO;
        cursos = CURSOS_DEMO;

        if (!modoDemo) {
            try {
                cursos = await TechSaberAPI.chamar('GET', '/api/cursos');
                atividades = await TechSaberAPI.chamar('GET', `/api/professores/${idProfessor}/atividades`);
            } catch (e) {
                cursos = CURSOS_DEMO;
                atividades = ATIVIDADES_DEMO;
                avisarModoDemo();
            }
        } else {
            avisarModoDemo();
        }

        cursos.forEach(c => {
            const opcao = document.createElement('option');
            opcao.value = c.id_curso;
            opcao.textContent = c.titulo;
            inputCurso.appendChild(opcao);
        });

        tabela.innerHTML = '';
        atividades.forEach(a => tabela.appendChild(criarLinha(a.id_conteudo, a.titulo, a.curso, formatarData(a.data_criacao))));
        if (atividades.length === 0) mostrarVazio();
    }

    function formatarData(valor) {
        const data = new Date(valor);
        return isNaN(data) ? '' : data.toLocaleDateString('pt-BR');
    }

    function mostrarVazio() {
        tabela.innerHTML = '<tr class="linha-vazia"><td colspan="5">Nenhuma atividade criada ainda.</td></tr>';
    }

    /* ---------- MODAL DE ADICIONAR ---------- */

    btnAbrir.addEventListener('click', () => modalAdd.showModal());

    btnCancelar.addEventListener('click', () => {
        limparErros();
        form.reset();
        modalAdd.close();
    });

    function limparErros() {
        document.querySelectorAll('.erro-campo').forEach(el => el.hidden = true);
        document.querySelectorAll('.field').forEach(el => el.classList.remove('com-erro'));
    }

    function marcarErro(campo, idErro) {
        campo.closest('.field').classList.add('com-erro');
        document.getElementById(idErro).hidden = false;
    }

    /* Publicar: valida, grava no banco e cria a linha no topo da tabela */
    form.addEventListener('submit', async (evento) => {
        evento.preventDefault();
        limparErros();

        const titulo  = inputTitulo.value.trim();
        const idCurso = parseInt(inputCurso.value, 10);
        const desc    = inputDesc.value.trim();
        let valido    = true;

        if (!titulo) {
            marcarErro(inputTitulo, 'erro-titulo');
            valido = false;
        }

        if (!idCurso) {
            marcarErro(inputCurso, 'erro-curso');
            valido = false;
        }

        if (!valido) return;

        const curso = cursos.find(c => c.id_curso === idCurso);
        let idNovo = proximoIdDemo++;

        if (!modoDemo) {
            try {
                const resposta = await TechSaberAPI.chamar('POST', `/api/professores/${idProfessor}/atividades`,
                    { idCurso, titulo, descricao: desc });
                idNovo = resposta.id;
            } catch (e) {
                mostrarAviso(e.message);
                return;
            }
        }

        const vazia = tabela.querySelector('.linha-vazia');
        if (vazia) vazia.remove();

        tabela.prepend(criarLinha(idNovo, titulo, curso ? curso.titulo : '', new Date().toLocaleDateString('pt-BR')));
        atualizarBotoesEdicao();

        form.reset();
        limparErros();
        modalAdd.close();

        mostrarAviso(`A atividade "${titulo}" foi publicada no curso ${curso ? curso.titulo : ''} para todos os alunos.`);
    });

    /* Cria uma linha da tabela com as células e os botões */
    function criarLinha(id, nome, cursoTexto, data) {
        const linha = document.createElement('tr');
        linha.dataset.id = id;

        const tdNome = document.createElement('td');
        tdNome.textContent = nome;

        const tdCurso = document.createElement('td');
        tdCurso.textContent = cursoTexto;

        const tdData = document.createElement('td');
        tdData.textContent = data;

        const tdStatus = document.createElement('td');
        const badge = document.createElement('span');
        badge.className = 'badge badge--active';
        badge.textContent = 'Ativa';
        tdStatus.appendChild(badge);

        const tdAcoes = document.createElement('td');
        const btnAcesse = document.createElement('button');
        btnAcesse.className = 'btn-action';
        btnAcesse.textContent = 'Acesse';
        tdAcoes.appendChild(btnAcesse);

        linha.append(tdNome, tdCurso, tdData, tdStatus, tdAcoes);
        return linha;
    }

    /* ---------- MODO DE EDIÇÃO E REMOVER ---------- */

    function atualizarBotoesEdicao() {
        tabela.querySelectorAll('tr').forEach(linha => {
            const acoes = linha.cells[4];
            if (!acoes) return;
            const existente = acoes.querySelector('.btn-remover');

            if (modoEdicao && !existente) {
                const btn = document.createElement('button');
                btn.className = 'btn-action btn-remover';
                btn.textContent = 'Remover';
                acoes.appendChild(btn);
            } else if (!modoEdicao && existente) {
                existente.remove();
            }
        });
    }

    btnEditar.addEventListener('click', () => {
        modoEdicao = !modoEdicao;
        btnEditar.textContent = modoEdicao ? 'Concluir' : 'Editar';
        btnEditar.setAttribute('aria-pressed', String(modoEdicao));
        tabelaWrap.classList.toggle('modo-edicao', modoEdicao);
        atualizarBotoesEdicao();
    });

    /* Cliques na tabela: remover (com confirmação) ou acessar */
    tabela.addEventListener('click', (evento) => {
        const btnRemover = evento.target.closest('.btn-remover');
        if (btnRemover) {
            const linha = btnRemover.closest('tr');
            const nome  = linha.cells[0].textContent;
            pedirConfirmacao(`Remover a atividade "${nome}"?`, async () => {
                if (!modoDemo) {
                    try {
                        await TechSaberAPI.chamar('DELETE', `/api/professores/${idProfessor}/atividades/${linha.dataset.id}`);
                    } catch (e) {
                        mostrarAviso(e.message);
                        return;
                    }
                }
                linha.remove();
                if (!tabela.querySelector('tr')) mostrarVazio();
            });
            return;
        }

        const btnAcesse = evento.target.closest('.btn-action');
        if (btnAcesse) {
            const nome = btnAcesse.closest('tr').cells[0].textContent;
            mostrarAviso(`Abrindo a atividade "${nome}". Essa tela ainda está em construção.`);
        }
    });

    carregar();
});
