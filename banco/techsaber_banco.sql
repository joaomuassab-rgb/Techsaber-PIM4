-- =====================================================================
-- TechSaber+ | PIM IV - Script completo do banco de dados (SQL Server)
-- Baseado no modelo conceitual (brModelo) da equipe, ajustado para:
--   * a lista de correções do sistema (sem turma, desempenho por aluno,
--     exclusão só lógica, um único administrador, perfil fixo);
--   * o que o site e a API precisam (senha do aluno, trilha/histórico,
--     nota de quiz e avaliação, frequência);
--   * o Manual do PIM IV, Etapa 7 (procedures e triggers).
--
-- Execute no SSMS ou no Azure Data Studio. O GO separa os lotes.
-- Pode ser executado de novo: a parte 0 apaga e recria tudo.
-- =====================================================================

IF DB_ID(N'plataforma_ensino') IS NULL
    CREATE DATABASE plataforma_ensino;
GO

USE plataforma_ensino;
GO

-- =====================================================================
-- PARTE 0 - LIMPEZA (permite rodar o script mais de uma vez)
-- =====================================================================
DROP PROCEDURE IF EXISTS sp_login, sp_cadastrar_aluno, sp_cadastrar_professor,
    sp_editar_usuario, sp_alterar_status_usuario, sp_registrar_acesso,
    sp_criar_conteudo, sp_concluir_atividade, sp_trilha_aluno, sp_desempenho_alunos,
    sp_listar_usuarios, sp_listar_conteudos, sp_concluir_etapa, sp_progresso_aluno,
    sp_remover_conteudo;
GO
DROP TABLE IF EXISTS acumula, escolhe, relatorio_aluno, perfil_aluno, conquista_modulo,
    modulo, exercicios, avaliacao_final, quiz, explicacao, agente_ia, progresso,
    xp_atividade, artigo, atividades, conteudo, curso, acesso_aluno, aluno, turma,
    professor, administrador;
GO

-- =====================================================================
-- PARTE 1 - USUÁRIOS
-- Cada perfil tem sua própria tabela, por isso o perfil nunca muda.
-- "status" substitui a exclusão: 'ativo' entra no sistema, 'inativo' não.
-- =====================================================================

-- ADMINISTRADOR (raiz da hierarquia). Só pode existir UM (ver trigger).
CREATE TABLE administrador (
    id_administrador  INT IDENTITY(1,1) NOT NULL,
    nome              NVARCHAR(100) NOT NULL,
    email             NVARCHAR(150) NOT NULL,
    senha             NVARCHAR(255) NOT NULL,   -- HASH (bcrypt), nunca a senha pura
    status            VARCHAR(20)   NOT NULL CONSTRAINT DF_administrador_status DEFAULT 'ativo',
    CONSTRAINT PK_administrador PRIMARY KEY (id_administrador),
    CONSTRAINT UQ_administrador_email UNIQUE (email),
    CONSTRAINT CK_administrador_status CHECK (status IN ('ativo','inativo'))
);
GO

-- ADMINISTRADOR (0,n) CADASTRA (1,1) PROFESSOR
CREATE TABLE professor (
    id_professor      INT IDENTITY(1,1) NOT NULL,
    id_administrador  INT NOT NULL,
    nome              NVARCHAR(100) NOT NULL,
    email             NVARCHAR(150) NOT NULL,
    senha             NVARCHAR(255) NOT NULL,   -- HASH
    status            VARCHAR(20)   NOT NULL CONSTRAINT DF_professor_status DEFAULT 'ativo',
    CONSTRAINT PK_professor PRIMARY KEY (id_professor),
    CONSTRAINT UQ_professor_email UNIQUE (email),
    CONSTRAINT CK_professor_status CHECK (status IN ('ativo','inativo')),
    CONSTRAINT FK_professor_administrador FOREIGN KEY (id_administrador)
        REFERENCES administrador (id_administrador)
);
GO

-- ALUNO: se cadastra sozinho pelo site. Não existe turma.
-- MUDANÇA: removidos id_turma e a tabela TURMA; adicionada a senha.
CREATE TABLE aluno (
    id_aluno           INT IDENTITY(1,1) NOT NULL,
    nome               NVARCHAR(100) NOT NULL,
    email              NVARCHAR(150) NOT NULL,
    senha              NVARCHAR(255) NOT NULL,  -- HASH
    status             VARCHAR(20)   NOT NULL CONSTRAINT DF_aluno_status DEFAULT 'ativo',
    xp_total           INT           NOT NULL CONSTRAINT DF_aluno_xp DEFAULT 0,  -- mantido por trigger
    ultimo_acesso      DATETIME2     NULL,
    data_cadastro      DATETIME2     NOT NULL CONSTRAINT DF_aluno_cadastro DEFAULT SYSDATETIME(),
    dias_consecutivos  INT           NOT NULL CONSTRAINT DF_aluno_dias DEFAULT 0,
    CONSTRAINT PK_aluno PRIMARY KEY (id_aluno),
    CONSTRAINT UQ_aluno_email UNIQUE (email),
    CONSTRAINT CK_aluno_status CHECK (status IN ('ativo','inativo'))
);
GO

-- NOVA: ALUNO (0,n) REGISTRA (1,1) ACESSO
-- Um registro por dia em que o aluno entrou. Base da "frequência geral".
CREATE TABLE acesso_aluno (
    id_aluno     INT  NOT NULL,
    data_acesso  DATE NOT NULL,
    CONSTRAINT PK_acesso_aluno PRIMARY KEY (id_aluno, data_acesso),
    CONSTRAINT FK_acesso_aluno FOREIGN KEY (id_aluno) REFERENCES aluno (id_aluno)
);
GO

-- =====================================================================
-- PARTE 2 - CURSO E CONTEÚDO
-- No sistema, a "matéria" do professor é o CURSO (Front-End, Back-End...).
-- =====================================================================
CREATE TABLE curso (
    id_curso   INT IDENTITY(1,1) NOT NULL,
    chave      VARCHAR(50)   NOT NULL,          -- nome usado no site (ex.: Front-End)
    titulo     NVARCHAR(150) NOT NULL,
    descricao  NVARCHAR(MAX) NULL,
    status     VARCHAR(20)   NOT NULL CONSTRAINT DF_curso_status DEFAULT 'ativo',
    CONSTRAINT PK_curso PRIMARY KEY (id_curso),
    CONSTRAINT UQ_curso_chave UNIQUE (chave),
    CONSTRAINT UQ_curso_titulo UNIQUE (titulo),
    CONSTRAINT CK_curso_status CHECK (status IN ('ativo','inativo'))
);
GO

-- PROFESSOR (0,n) CRIA (1,1) CONTEUDO  |  CURSO (0,n) PERTENCE (1,1) CONTEUDO
-- É a "Nova atividade" do painel do professor: escolhe o curso e informa
-- só título e descrição. Vale para todos os alunos do curso (sem turma).
CREATE TABLE conteudo (
    id_conteudo   INT IDENTITY(1,1) NOT NULL,
    id_professor  INT NOT NULL,
    id_curso      INT NOT NULL,
    titulo        NVARCHAR(150) NOT NULL,
    descricao     NVARCHAR(MAX) NULL,
    data_criacao  DATETIME2 NOT NULL CONSTRAINT DF_conteudo_data DEFAULT SYSDATETIME(),
    CONSTRAINT PK_conteudo PRIMARY KEY (id_conteudo),
    CONSTRAINT FK_conteudo_professor FOREIGN KEY (id_professor) REFERENCES professor (id_professor),
    CONSTRAINT FK_conteudo_curso     FOREIGN KEY (id_curso)     REFERENCES curso (id_curso)
);
GO

-- CURSO (1,n) POSSUI (1,1) ATIVIDADES
-- São as etapas da trilha. MUDANÇA: "ordem" (posição na trilha) e "tipo" controlado.
CREATE TABLE atividades (
    id_atividade  INT IDENTITY(1,1) NOT NULL,
    id_curso      INT NOT NULL,
    titulo        NVARCHAR(150) NOT NULL,
    descricao     NVARCHAR(MAX) NULL,
    tipo          VARCHAR(30)   NOT NULL CONSTRAINT DF_atividades_tipo DEFAULT 'artigo',
    ordem         INT           NOT NULL CONSTRAINT DF_atividades_ordem DEFAULT 1,
    CONSTRAINT PK_atividades PRIMARY KEY (id_atividade),
    CONSTRAINT FK_atividades_curso FOREIGN KEY (id_curso) REFERENCES curso (id_curso),
    CONSTRAINT CK_atividades_tipo CHECK (tipo IN ('artigo','quiz','avaliacao','exercicio')),
    CONSTRAINT UQ_atividades_ordem UNIQUE (id_curso, ordem)
);
GO

-- ARTIGO (1,1) CONTÉM (0,1) ATIVIDADES -> 1:1 (UNIQUE)
CREATE TABLE artigo (
    id_artigo     INT IDENTITY(1,1) NOT NULL,
    id_atividade  INT NOT NULL,
    titulo        NVARCHAR(150) NOT NULL,
    texto         NVARCHAR(MAX) NULL,
    CONSTRAINT PK_artigo PRIMARY KEY (id_artigo),
    CONSTRAINT UQ_artigo_atividade UNIQUE (id_atividade),
    CONSTRAINT FK_artigo_atividade FOREIGN KEY (id_atividade) REFERENCES atividades (id_atividade)
);
GO

-- ALUNO (0,n) ACUMULA (1,1) XP  |  ATIVIDADES (0,n) GANHA (1,1) XP
-- MUDANÇA: o aluno só ganha XP uma vez por atividade (UNIQUE) e fica a data.
CREATE TABLE xp_atividade (
    id_xp         INT IDENTITY(1,1) NOT NULL,
    id_aluno      INT NOT NULL,
    id_atividade  INT NOT NULL,
    pontos        INT NOT NULL CONSTRAINT DF_xp_pontos DEFAULT 0,
    data_ganho    DATETIME2 NOT NULL CONSTRAINT DF_xp_data DEFAULT SYSDATETIME(),
    CONSTRAINT PK_xp_atividade PRIMARY KEY (id_xp),
    CONSTRAINT UQ_xp_aluno_atividade UNIQUE (id_aluno, id_atividade),
    CONSTRAINT CK_xp_pontos CHECK (pontos >= 0),
    CONSTRAINT FK_xp_aluno     FOREIGN KEY (id_aluno)     REFERENCES aluno (id_aluno),
    CONSTRAINT FK_xp_atividade FOREIGN KEY (id_atividade) REFERENCES atividades (id_atividade)
);
GO

-- NOVA: ALUNO (0,n) CONCLUI (0,n) ATIVIDADES  (N:N com atributos)
-- Histórico da trilha: o que o aluno concluiu, quando e com qual nota.
-- É o que a Biblioteca usa para mostrar "onde o aluno parou".
CREATE TABLE progresso (
    id_aluno        INT NOT NULL,
    id_atividade    INT NOT NULL,
    data_conclusao  DATETIME2    NOT NULL CONSTRAINT DF_progresso_data DEFAULT SYSDATETIME(),
    nota            DECIMAL(5,2) NULL,       -- usada em quiz e avaliação
    CONSTRAINT PK_progresso PRIMARY KEY (id_aluno, id_atividade),
    CONSTRAINT CK_progresso_nota CHECK (nota IS NULL OR nota BETWEEN 0 AND 10),
    CONSTRAINT FK_progresso_aluno     FOREIGN KEY (id_aluno)     REFERENCES aluno (id_aluno),
    CONSTRAINT FK_progresso_atividade FOREIGN KEY (id_atividade) REFERENCES atividades (id_atividade)
);
GO

-- =====================================================================
-- PARTE 3 - AGENTE IA, EXPLICAÇÃO, QUIZ
-- (o agente só aparece para o aluno: essa regra fica no site e na API)
-- =====================================================================
CREATE TABLE agente_ia (
    id_agente  INT IDENTITY(1,1) NOT NULL,
    nome       NVARCHAR(100) NOT NULL,
    descricao  NVARCHAR(MAX) NULL,
    pergunta   NVARCHAR(MAX) NULL,
    resposta   NVARCHAR(MAX) NULL,
    CONSTRAINT PK_agente_ia PRIMARY KEY (id_agente)
);
GO

-- AGENTE IA (0,n) MOSTRA (1,1) EXPLICAÇÃO
CREATE TABLE explicacao (
    id_explicacao  INT IDENTITY(1,1) NOT NULL,
    id_agente      INT NOT NULL,
    texto          NVARCHAR(MAX) NOT NULL,
    CONSTRAINT PK_explicacao PRIMARY KEY (id_explicacao),
    CONSTRAINT FK_explicacao_agente FOREIGN KEY (id_agente) REFERENCES agente_ia (id_agente)
);
GO

-- AGENTE IA (1,n) ANALISA (1,1) QUIZ
CREATE TABLE quiz (
    id_quiz              INT IDENTITY(1,1) NOT NULL,
    id_agente            INT NOT NULL,
    titulo               NVARCHAR(150) NOT NULL,
    quantidade_questoes  INT NOT NULL CONSTRAINT DF_quiz_qtd DEFAULT 0,
    correta              NVARCHAR(255) NULL,
    CONSTRAINT PK_quiz PRIMARY KEY (id_quiz),
    CONSTRAINT FK_quiz_agente FOREIGN KEY (id_agente) REFERENCES agente_ia (id_agente)
);
GO

-- =====================================================================
-- PARTE 4 - AVALIAÇÃO FINAL, EXERCÍCIOS, MÓDULO, CONQUISTA
-- =====================================================================
CREATE TABLE avaliacao_final (
    id_avaliacao  INT IDENTITY(1,1) NOT NULL,
    titulo        NVARCHAR(150) NOT NULL,
    nota_minima   DECIMAL(5,2)  NOT NULL CONSTRAINT DF_avaliacao_nota DEFAULT 0,
    CONSTRAINT PK_avaliacao_final PRIMARY KEY (id_avaliacao)
);
GO

-- EXERCÍCIOS pertence a ATIVIDADES, a QUIZ ou a AVALIAÇÃO FINAL (só um deles).
CREATE TABLE exercicios (
    id_exercicio  INT IDENTITY(1,1) NOT NULL,
    id_atividade  INT NULL,
    id_quiz       INT NULL,
    id_avaliacao  INT NULL,
    enunciado     NVARCHAR(MAX) NOT NULL,
    CONSTRAINT PK_exercicios PRIMARY KEY (id_exercicio),
    CONSTRAINT FK_exercicios_atividade FOREIGN KEY (id_atividade) REFERENCES atividades (id_atividade),
    CONSTRAINT FK_exercicios_quiz      FOREIGN KEY (id_quiz)      REFERENCES quiz (id_quiz),
    CONSTRAINT FK_exercicios_avaliacao FOREIGN KEY (id_avaliacao) REFERENCES avaliacao_final (id_avaliacao),
    CONSTRAINT CK_exercicios_um_pai CHECK (
        (CASE WHEN id_atividade IS NULL THEN 0 ELSE 1 END
       + CASE WHEN id_quiz      IS NULL THEN 0 ELSE 1 END
       + CASE WHEN id_avaliacao IS NULL THEN 0 ELSE 1 END) = 1
    )
);
GO

-- AVALIAÇÃO FINAL (1,1) CONCLUI (1,1) MÓDULO -> 1:1 (UNIQUE)
-- MUDANÇA: CURSO (0,n) TEM (1,1) MÓDULO, para saber de qual curso é o módulo.
CREATE TABLE modulo (
    id_modulo     INT IDENTITY(1,1) NOT NULL,
    id_curso      INT NOT NULL,
    id_avaliacao  INT NOT NULL,
    nome          NVARCHAR(100) NOT NULL,
    ordem         INT NOT NULL CONSTRAINT DF_modulo_ordem DEFAULT 1,
    CONSTRAINT PK_modulo PRIMARY KEY (id_modulo),
    CONSTRAINT UQ_modulo_avaliacao UNIQUE (id_avaliacao),
    CONSTRAINT FK_modulo_curso     FOREIGN KEY (id_curso)     REFERENCES curso (id_curso),
    CONSTRAINT FK_modulo_avaliacao FOREIGN KEY (id_avaliacao) REFERENCES avaliacao_final (id_avaliacao)
);
GO

-- MÓDULO (1,1) RECOMPENSA (1,1) CONQUISTA MÓDULO -> 1:1 (UNIQUE)
CREATE TABLE conquista_modulo (
    id_conquista  INT IDENTITY(1,1) NOT NULL,
    id_modulo     INT NOT NULL,
    nome          NVARCHAR(100) NOT NULL,
    descricao     NVARCHAR(MAX) NULL,
    CONSTRAINT PK_conquista_modulo PRIMARY KEY (id_conquista),
    CONSTRAINT UQ_conquista_modulo UNIQUE (id_modulo),
    CONSTRAINT FK_conquista_modulo FOREIGN KEY (id_modulo) REFERENCES modulo (id_modulo)
);
GO

-- =====================================================================
-- PARTE 5 - PERFIL E RELATÓRIO
-- =====================================================================
-- PERFIL ALUNO (1,1) ligado a ALUNO (1:1). Criado sozinho por trigger.
CREATE TABLE perfil_aluno (
    id_perfil  INT IDENTITY(1,1) NOT NULL,
    id_aluno   INT NOT NULL,
    nivel      INT NOT NULL CONSTRAINT DF_perfil_nivel DEFAULT 1,   -- mantido por trigger
    xp_total   INT NOT NULL CONSTRAINT DF_perfil_xp DEFAULT 0,      -- mantido por trigger
    CONSTRAINT PK_perfil_aluno PRIMARY KEY (id_perfil),
    CONSTRAINT UQ_perfil_aluno UNIQUE (id_aluno),
    CONSTRAINT FK_perfil_aluno FOREIGN KEY (id_aluno) REFERENCES aluno (id_aluno)
);
GO

-- PROFESSOR (0,n) GERA (1,1) RELATÓRIO ALUNO (um relatório por aluno, sem turma)
CREATE TABLE relatorio_aluno (
    id_relatorio  INT IDENTITY(1,1) NOT NULL,
    id_professor  INT NOT NULL,
    id_aluno      INT NOT NULL,
    data_geracao  DATETIME2 NOT NULL CONSTRAINT DF_relatorio_data DEFAULT SYSDATETIME(),
    desempenho    DECIMAL(5,2) NULL,
    CONSTRAINT PK_relatorio_aluno PRIMARY KEY (id_relatorio),
    CONSTRAINT FK_relatorio_professor FOREIGN KEY (id_professor) REFERENCES professor (id_professor),
    CONSTRAINT FK_relatorio_aluno     FOREIGN KEY (id_aluno)     REFERENCES aluno (id_aluno)
);
GO

-- ALUNO (0,n) ESCOLHE (0,n) CURSO  (cursos que o aluno abriu na Biblioteca)
CREATE TABLE escolhe (
    id_aluno     INT NOT NULL,
    id_curso     INT NOT NULL,
    data_inicio  DATETIME2 NOT NULL CONSTRAINT DF_escolhe_data DEFAULT SYSDATETIME(),
    CONSTRAINT PK_escolhe PRIMARY KEY (id_aluno, id_curso),
    CONSTRAINT FK_escolhe_aluno FOREIGN KEY (id_aluno) REFERENCES aluno (id_aluno),
    CONSTRAINT FK_escolhe_curso FOREIGN KEY (id_curso) REFERENCES curso (id_curso)
);
GO

-- PERFIL ALUNO (0,n) ACUMULA (0,n) CONQUISTA MÓDULO
CREATE TABLE acumula (
    id_conquista  INT NOT NULL,
    id_perfil     INT NOT NULL,
    CONSTRAINT PK_acumula PRIMARY KEY (id_conquista, id_perfil),
    CONSTRAINT FK_acumula_conquista FOREIGN KEY (id_conquista) REFERENCES conquista_modulo (id_conquista),
    CONSTRAINT FK_acumula_perfil    FOREIGN KEY (id_perfil)    REFERENCES perfil_aluno (id_perfil)
);
GO

-- =====================================================================
-- PARTE 6 - TRIGGERS (Manual PIM IV, Etapa 7)
-- =====================================================================

-- T1. Só pode existir UM administrador.
CREATE TRIGGER trg_administrador_unico
ON administrador
AFTER INSERT
AS
BEGIN
    SET NOCOUNT ON;
    IF (SELECT COUNT(*) FROM administrador) > 1
        THROW 50001, N'Só pode existir um administrador no sistema.', 1;
END;
GO

-- T2. Aluno nunca é apagado: o DELETE vira desativação.
CREATE TRIGGER trg_aluno_sem_exclusao
ON aluno
INSTEAD OF DELETE
AS
BEGIN
    SET NOCOUNT ON;
    UPDATE a SET status = 'inativo'
    FROM aluno a
    JOIN deleted d ON d.id_aluno = a.id_aluno;
END;
GO

-- T3. Professor nunca é apagado: o DELETE vira desativação.
CREATE TRIGGER trg_professor_sem_exclusao
ON professor
INSTEAD OF DELETE
AS
BEGIN
    SET NOCOUNT ON;
    UPDATE p SET status = 'inativo'
    FROM professor p
    JOIN deleted d ON d.id_professor = p.id_professor;
END;
GO

-- T4. Todo aluno novo ganha o seu perfil (nível 1, 0 XP).
CREATE TRIGGER trg_aluno_cria_perfil
ON aluno
AFTER INSERT
AS
BEGIN
    SET NOCOUNT ON;
    INSERT INTO perfil_aluno (id_aluno)
    SELECT i.id_aluno FROM inserted i
    WHERE NOT EXISTS (SELECT 1 FROM perfil_aluno p WHERE p.id_aluno = i.id_aluno);
END;
GO

-- T5. Ao ganhar XP, atualiza o total do aluno e o nível (novo nível a cada 150 XP).
CREATE TRIGGER trg_xp_atualiza_total
ON xp_atividade
AFTER INSERT, UPDATE, DELETE
AS
BEGIN
    SET NOCOUNT ON;
    ;WITH afetados AS (
        SELECT id_aluno FROM inserted
        UNION
        SELECT id_aluno FROM deleted
    ),
    totais AS (
        SELECT af.id_aluno,
               ISNULL((SELECT SUM(x.pontos) FROM xp_atividade x WHERE x.id_aluno = af.id_aluno), 0) AS total
        FROM afetados af
    )
    UPDATE a SET xp_total = t.total
    FROM aluno a JOIN totais t ON t.id_aluno = a.id_aluno;

    UPDATE p SET xp_total = a.xp_total,
                 nivel    = 1 + a.xp_total / 150
    FROM perfil_aluno p
    JOIN aluno a ON a.id_aluno = p.id_aluno
    WHERE a.id_aluno IN (SELECT id_aluno FROM inserted UNION SELECT id_aluno FROM deleted);
END;
GO

-- =====================================================================
-- PARTE 7 - PROCEDURES (usadas pela API)
-- =====================================================================

-- P1. Login: a tela escolhe o perfil antes. Só devolve usuário ATIVO.
--     A API compara a senha digitada com o hash devolvido.
CREATE PROCEDURE sp_login
    @perfil VARCHAR(20),
    @email  NVARCHAR(150)
AS
BEGIN
    SET NOCOUNT ON;
    IF @perfil = 'aluno'
        SELECT id_aluno AS id, nome, email, senha, 'aluno' AS perfil
        FROM aluno WHERE email = @email AND status = 'ativo';
    ELSE IF @perfil = 'professor'
        SELECT id_professor AS id, nome, email, senha, 'professor' AS perfil
        FROM professor WHERE email = @email AND status = 'ativo';
    ELSE IF @perfil = 'admin'
        SELECT id_administrador AS id, nome, email, senha, 'admin' AS perfil
        FROM administrador WHERE email = @email AND status = 'ativo';
    ELSE
        THROW 50002, N'Perfil inválido. Use aluno, professor ou admin.', 1;
END;
GO

-- P2. Aluno se cadastra sozinho pelo site.
CREATE PROCEDURE sp_cadastrar_aluno
    @nome       NVARCHAR(100),
    @email      NVARCHAR(150),
    @senha_hash NVARCHAR(255)
AS
BEGIN
    SET NOCOUNT ON;
    IF EXISTS (SELECT 1 FROM aluno WHERE email = @email)
       OR EXISTS (SELECT 1 FROM professor WHERE email = @email)
       OR EXISTS (SELECT 1 FROM administrador WHERE email = @email)
        THROW 50003, N'Este e-mail já está cadastrado.', 1;

    INSERT INTO aluno (nome, email, senha) VALUES (@nome, @email, @senha_hash);
    SELECT CAST(SCOPE_IDENTITY() AS INT) AS id_aluno;
END;
GO

-- P3. Só o administrador cadastra professor.
CREATE PROCEDURE sp_cadastrar_professor
    @id_administrador INT,
    @nome             NVARCHAR(100),
    @email            NVARCHAR(150),
    @senha_hash       NVARCHAR(255)
AS
BEGIN
    SET NOCOUNT ON;
    IF NOT EXISTS (SELECT 1 FROM administrador
                   WHERE id_administrador = @id_administrador AND status = 'ativo')
        THROW 50004, N'Somente o administrador pode cadastrar professores.', 1;

    IF EXISTS (SELECT 1 FROM aluno WHERE email = @email)
       OR EXISTS (SELECT 1 FROM professor WHERE email = @email)
       OR EXISTS (SELECT 1 FROM administrador WHERE email = @email)
        THROW 50003, N'Este e-mail já está cadastrado.', 1;

    INSERT INTO professor (id_administrador, nome, email, senha)
    VALUES (@id_administrador, @nome, @email, @senha_hash);
    SELECT CAST(SCOPE_IDENTITY() AS INT) AS id_professor;
END;
GO

-- P4. Editar usuário: muda nome e e-mail. NÃO existe troca de perfil.
CREATE PROCEDURE sp_editar_usuario
    @perfil VARCHAR(20),
    @id     INT,
    @nome   NVARCHAR(100),
    @email  NVARCHAR(150)
AS
BEGIN
    SET NOCOUNT ON;
    IF @perfil = 'aluno'
        UPDATE aluno SET nome = @nome, email = @email WHERE id_aluno = @id;
    ELSE IF @perfil = 'professor'
        UPDATE professor SET nome = @nome, email = @email WHERE id_professor = @id;
    ELSE
        THROW 50002, N'Perfil inválido. Use aluno ou professor.', 1;
END;
GO

-- P5. Ativar ou desativar acesso (os dados continuam no banco).
CREATE PROCEDURE sp_alterar_status_usuario
    @perfil VARCHAR(20),
    @id     INT,
    @status VARCHAR(20)
AS
BEGIN
    SET NOCOUNT ON;
    IF @status NOT IN ('ativo','inativo')
        THROW 50005, N'Status inválido. Use ativo ou inativo.', 1;

    IF @perfil = 'aluno'
        UPDATE aluno SET status = @status WHERE id_aluno = @id;
    ELSE IF @perfil = 'professor'
        UPDATE professor SET status = @status WHERE id_professor = @id;
    ELSE
        THROW 50002, N'Perfil inválido. Use aluno ou professor.', 1;
END;
GO

-- P6. Registra o acesso do dia e atualiza a ofensiva (dias seguidos).
CREATE PROCEDURE sp_registrar_acesso
    @id_aluno INT
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @hoje DATE = CAST(SYSDATETIME() AS DATE);

    IF NOT EXISTS (SELECT 1 FROM acesso_aluno WHERE id_aluno = @id_aluno AND data_acesso = @hoje)
    BEGIN
        DECLARE @ontem_acessou BIT =
            CASE WHEN EXISTS (SELECT 1 FROM acesso_aluno
                              WHERE id_aluno = @id_aluno
                                AND data_acesso = DATEADD(DAY, -1, @hoje)) THEN 1 ELSE 0 END;

        INSERT INTO acesso_aluno (id_aluno, data_acesso) VALUES (@id_aluno, @hoje);

        UPDATE aluno
        SET dias_consecutivos = CASE WHEN @ontem_acessou = 1 THEN dias_consecutivos + 1 ELSE 1 END
        WHERE id_aluno = @id_aluno;
    END

    UPDATE aluno SET ultimo_acesso = SYSDATETIME() WHERE id_aluno = @id_aluno;
END;
GO

-- P7. Professor cria a atividade dele: escolhe o curso e informa título e descrição.
CREATE PROCEDURE sp_criar_conteudo
    @id_professor INT,
    @id_curso     INT,
    @titulo       NVARCHAR(150),
    @descricao    NVARCHAR(MAX)
AS
BEGIN
    SET NOCOUNT ON;
    IF NOT EXISTS (SELECT 1 FROM professor WHERE id_professor = @id_professor AND status = 'ativo')
        THROW 50006, N'Professor inexistente ou desativado.', 1;

    INSERT INTO conteudo (id_professor, id_curso, titulo, descricao)
    VALUES (@id_professor, @id_curso, @titulo, @descricao);
    SELECT CAST(SCOPE_IDENTITY() AS INT) AS id_conteudo;
END;
GO

-- P8. Aluno conclui uma etapa da trilha (artigo, quiz ou avaliação).
--     Guarda o progresso e dá o XP uma única vez.
CREATE PROCEDURE sp_concluir_atividade
    @id_aluno     INT,
    @id_atividade INT,
    @pontos       INT          = 0,
    @nota         DECIMAL(5,2) = NULL
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @id_curso INT = (SELECT id_curso FROM atividades WHERE id_atividade = @id_atividade);

    IF @id_curso IS NULL
        THROW 50007, N'Atividade inexistente.', 1;
    IF NOT EXISTS (SELECT 1 FROM aluno WHERE id_aluno = @id_aluno AND status = 'ativo')
        THROW 50008, N'Aluno inexistente ou desativado.', 1;

    IF NOT EXISTS (SELECT 1 FROM escolhe WHERE id_aluno = @id_aluno AND id_curso = @id_curso)
        INSERT INTO escolhe (id_aluno, id_curso) VALUES (@id_aluno, @id_curso);

    IF NOT EXISTS (SELECT 1 FROM progresso WHERE id_aluno = @id_aluno AND id_atividade = @id_atividade)
        INSERT INTO progresso (id_aluno, id_atividade, nota) VALUES (@id_aluno, @id_atividade, @nota);
    ELSE IF @nota IS NOT NULL
        UPDATE progresso
        SET nota = CASE WHEN nota IS NULL OR @nota > nota THEN @nota ELSE nota END
        WHERE id_aluno = @id_aluno AND id_atividade = @id_atividade;

    IF @pontos > 0
       AND NOT EXISTS (SELECT 1 FROM xp_atividade WHERE id_aluno = @id_aluno AND id_atividade = @id_atividade)
        INSERT INTO xp_atividade (id_aluno, id_atividade, pontos) VALUES (@id_aluno, @id_atividade, @pontos);
END;
GO

-- P9. Trilha do curso com o histórico do aluno (para a Biblioteca / curso.html).
CREATE PROCEDURE sp_trilha_aluno
    @id_aluno INT,
    @id_curso INT
AS
BEGIN
    SET NOCOUNT ON;
    SELECT atv.id_atividade, atv.ordem, atv.titulo, atv.tipo,
           CASE WHEN p.id_aluno IS NULL THEN 0 ELSE 1 END AS concluida,
           p.data_conclusao, p.nota
    FROM atividades atv
    LEFT JOIN progresso p ON p.id_atividade = atv.id_atividade AND p.id_aluno = @id_aluno
    WHERE atv.id_curso = @id_curso
    ORDER BY atv.ordem;
END;
GO

-- P10. Desempenho e frequência POR ALUNO (painel do admin e do professor).
CREATE PROCEDURE sp_desempenho_alunos
    @dias INT = 30   -- janela da frequência
AS
BEGIN
    SET NOCOUNT ON;
    SELECT a.id_aluno, a.nome, a.email, a.status,
           a.xp_total,
           ISNULL(pf.nivel, 1) AS nivel,
           (SELECT COUNT(*) FROM progresso p WHERE p.id_aluno = a.id_aluno) AS atividades_concluidas,
           (SELECT COUNT(*) FROM atividades atv
             JOIN escolhe e ON e.id_curso = atv.id_curso
             WHERE e.id_aluno = a.id_aluno) AS atividades_dos_cursos,
           (SELECT AVG(p.nota) FROM progresso p WHERE p.id_aluno = a.id_aluno AND p.nota IS NOT NULL) AS media_notas,
           (SELECT COUNT(*) FROM acesso_aluno ac
             WHERE ac.id_aluno = a.id_aluno
               AND ac.data_acesso >= DATEADD(DAY, -@dias, CAST(SYSDATETIME() AS DATE))) AS dias_com_acesso,
           CAST(100.0 * (SELECT COUNT(*) FROM acesso_aluno ac
                          WHERE ac.id_aluno = a.id_aluno
                            AND ac.data_acesso >= DATEADD(DAY, -@dias, CAST(SYSDATETIME() AS DATE)))
                / @dias AS DECIMAL(5,1)) AS frequencia_percentual,
           a.dias_consecutivos,
           a.ultimo_acesso
    FROM aluno a
    LEFT JOIN perfil_aluno pf ON pf.id_aluno = a.id_aluno
    ORDER BY a.nome;
END;
GO

-- P11. Lista de professores ou alunos (painel do admin).
CREATE PROCEDURE sp_listar_usuarios
    @perfil VARCHAR(20)
AS
BEGIN
    SET NOCOUNT ON;
    IF @perfil = 'professor'
        SELECT id_professor AS id, nome, email, status FROM professor ORDER BY nome;
    ELSE IF @perfil = 'aluno'
        SELECT id_aluno AS id, nome, email, status FROM aluno ORDER BY nome;
    ELSE
        THROW 50002, N'Perfil inválido. Use aluno ou professor.', 1;
END;
GO

-- P12. Atividades criadas por um professor (painel do professor).
CREATE PROCEDURE sp_listar_conteudos
    @id_professor INT
AS
BEGIN
    SET NOCOUNT ON;
    SELECT c.id_conteudo, c.titulo, c.descricao, c.data_criacao,
           cu.id_curso, cu.chave AS curso_chave, cu.titulo AS curso
    FROM conteudo c
    JOIN curso cu ON cu.id_curso = c.id_curso
    WHERE c.id_professor = @id_professor
    ORDER BY c.data_criacao DESC;
END;
GO

-- P13. Conclui a etapa pelo nome do curso no site e a posição na trilha.
CREATE PROCEDURE sp_concluir_etapa
    @id_aluno    INT,
    @curso_chave VARCHAR(50),
    @ordem       INT,
    @pontos      INT          = 0,
    @nota        DECIMAL(5,2) = NULL
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @id_atividade INT =
        (SELECT atv.id_atividade
         FROM atividades atv JOIN curso cu ON cu.id_curso = atv.id_curso
         WHERE cu.chave = @curso_chave AND atv.ordem = @ordem);

    IF @id_atividade IS NULL
        THROW 50007, N'Atividade inexistente.', 1;

    EXEC sp_concluir_atividade @id_aluno, @id_atividade, @pontos, @nota;
END;
GO

-- P14. Quantas etapas o aluno concluiu em cada curso (o site usa para a trilha).
CREATE PROCEDURE sp_progresso_aluno
    @id_aluno INT
AS
BEGIN
    SET NOCOUNT ON;
    SELECT cu.chave AS curso,
           COUNT(p.id_atividade) AS etapas_concluidas,
           (SELECT COUNT(*) FROM atividades a2 WHERE a2.id_curso = cu.id_curso) AS total_etapas
    FROM curso cu
    JOIN atividades atv ON atv.id_curso = cu.id_curso
    JOIN progresso p   ON p.id_atividade = atv.id_atividade AND p.id_aluno = @id_aluno
    GROUP BY cu.id_curso, cu.chave;
END;
GO

-- P15. Professor remove uma atividade que ele mesmo criou.
CREATE PROCEDURE sp_remover_conteudo
    @id_professor INT,
    @id_conteudo  INT
AS
BEGIN
    SET NOCOUNT ON;
    IF NOT EXISTS (SELECT 1 FROM conteudo WHERE id_conteudo = @id_conteudo AND id_professor = @id_professor)
        THROW 50009, N'Atividade não encontrada para este professor.', 1;

    DELETE FROM conteudo WHERE id_conteudo = @id_conteudo AND id_professor = @id_professor;
END;
GO

-- =====================================================================
-- PARTE 8 - CARGA INICIAL
-- Senhas no mesmo formato de hash da API (PBKDF2-SHA256, 100000 iterações).
-- =====================================================================

-- O administrador único.  Login: admin@techsaber.com | senha: admin123
INSERT INTO administrador (nome, email, senha)
VALUES (N'Administrador TechSaber+', N'admin@techsaber.com',
        N'100000.S1eNOWWByf4IKQxF81u2Fw==.NsKbi+t9UoEPuFyRBS++mWo5SvPGBluf1U4mP7d1L9c=');
GO

-- Professor de demonstração, cadastrado pelo admin.  professor@techsaber.com | prof123
INSERT INTO professor (id_administrador, nome, email, senha)
SELECT id_administrador, N'Professor Teste', N'professor@techsaber.com',
       N'100000.4bbT9gUzThRBqKe/goJkjg==.gIYqf8dvAqQ9IXCkqzADv+7KDHFF5JfCfJlqIzAk2bA='
FROM administrador;
GO

-- Aluno de demonstração.  aluno@techsaber.com | aluno123
INSERT INTO aluno (nome, email, senha)
VALUES (N'Aluno Teste', N'aluno@techsaber.com',
        N'100000.jHAly7I+cAW5eu/dUVjHZg==.L3FxppaqGPbtRq/9NTLPGGG7J6unEfSFcuhGtu/kAfQ=');
GO

-- Os cursos do site (a "chave" é o nome usado nos links).
INSERT INTO curso (chave, titulo, descricao) VALUES
    ('Front-End',               N'Front-End',               N'HTML, CSS e JavaScript'),
    ('Back-End',                N'Back-End',                N'C#, .NET e orientação a objetos'),
    ('Banco-de-Dados',          N'Banco de Dados',          N'SQL básico e avançado'),
    ('Engenharia-de-Software',  N'Engenharia de Software',  N'Scrum, práticas ágeis e qualidade'),
    ('Soft-Skills',             N'Soft Skills',             N'Comunicação e liderança'),
    ('Acessibilidade-Libras',   N'Acessibilidade (Libras)', N'Libras e acessibilidade digital'),
    ('Inteligencia-Artificial', N'Inteligência Artificial', N'Fundamentos, ética e IA avançada');
GO

-- As 5 etapas de cada trilha, na mesma ordem do site:
-- 1 artigo, 2 artigo, 3 quiz, 4 quiz, 5 avaliação final.
INSERT INTO atividades (id_curso, titulo, descricao, tipo, ordem)
SELECT cu.id_curso, v.titulo, v.descricao, v.tipo, v.ordem
FROM (VALUES
    ('Front-End', 1, 'artigo', N'HTML Semântico', N'Tags semânticas, DOM e estrutura de páginas web.'),
    ('Front-End', 2, 'artigo', N'CSS3 e Estilização', N'Flexbox, Grid, Box Model e responsividade.'),
    ('Front-End', 3, 'quiz', N'Quiz HTML', N'5 questões sobre HTML semântico.'),
    ('Front-End', 4, 'quiz', N'Quiz CSS', N'5 questões sobre CSS3 e estilização.'),
    ('Front-End', 5, 'avaliacao', N'Avaliação Final', N'10 questões sobre Front-End.'),
    ('Back-End', 1, 'artigo', N'C# e .NET', N'CLR, tipos de dados e gerenciamento de memória.'),
    ('Back-End', 2, 'artigo', N'POO em C#', N'Interfaces, LINQ, async/await e tratamento de erros.'),
    ('Back-End', 3, 'quiz', N'Quiz C# Básico', N'5 questões sobre C# e .NET.'),
    ('Back-End', 4, 'quiz', N'Quiz POO', N'5 questões sobre orientação a objetos em C#.'),
    ('Back-End', 5, 'avaliacao', N'Avaliação Final', N'10 questões sobre Back-End.'),
    ('Banco-de-Dados', 1, 'artigo', N'SQL Básico', N'SELECT, WHERE, JOIN e comandos essenciais.'),
    ('Banco-de-Dados', 2, 'artigo', N'SQL Avançado', N'ACID, normalização, views e data warehouse.'),
    ('Banco-de-Dados', 3, 'quiz', N'Quiz SQL Básico', N'5 questões sobre comandos SQL básicos.'),
    ('Banco-de-Dados', 4, 'quiz', N'Quiz SQL Avançado', N'5 questões sobre conceitos avançados.'),
    ('Banco-de-Dados', 5, 'avaliacao', N'Avaliação Final', N'10 questões sobre Banco de Dados.'),
    ('Engenharia-de-Software', 1, 'artigo', N'Manifesto e Scrum', N'Princípios ágeis, Sprints e cerimônias.'),
    ('Engenharia-de-Software', 2, 'artigo', N'Práticas Avançadas', N'CI, refatoração, MVP, UML e microserviços.'),
    ('Engenharia-de-Software', 3, 'quiz', N'Quiz Scrum', N'5 questões sobre Scrum.'),
    ('Engenharia-de-Software', 4, 'quiz', N'Quiz Eng. Software', N'5 questões sobre práticas avançadas.'),
    ('Engenharia-de-Software', 5, 'avaliacao', N'Avaliação Final', N'10 questões sobre Engenharia de Software.'),
    ('Soft-Skills', 1, 'artigo', N'Comunicação', N'Comunicação assertiva, escuta ativa e feedback.'),
    ('Soft-Skills', 2, 'artigo', N'Liderança', N'Liderança, inteligência emocional e resiliência.'),
    ('Soft-Skills', 3, 'quiz', N'Quiz Comunicação', N'5 questões sobre comunicação.'),
    ('Soft-Skills', 4, 'quiz', N'Quiz Liderança', N'5 questões sobre liderança.'),
    ('Soft-Skills', 5, 'avaliacao', N'Avaliação Final', N'10 questões sobre Soft Skills.'),
    ('Acessibilidade-Libras', 1, 'artigo', N'Introdução a Libras', N'Lei 10.436, história e importância da Libras.'),
    ('Acessibilidade-Libras', 2, 'artigo', N'Gramática Libras', N'Classificadores, configuração de mão e cultura.'),
    ('Acessibilidade-Libras', 3, 'quiz', N'Quiz Libras Básico', N'5 questões sobre introdução à Libras.'),
    ('Acessibilidade-Libras', 4, 'quiz', N'Quiz Gramática', N'5 questões sobre gramática e cultura surda.'),
    ('Acessibilidade-Libras', 5, 'avaliacao', N'Avaliação Final', N'10 questões sobre Libras.'),
    ('Inteligencia-Artificial', 1, 'artigo', N'Fundamentos de IA', N'Machine Learning, Deep Learning e IA Generativa.'),
    ('Inteligencia-Artificial', 2, 'artigo', N'IA Avançada', N'Ética, viés, redes neurais e processamento.'),
    ('Inteligencia-Artificial', 3, 'quiz', N'Quiz IA Básico', N'5 questões sobre fundamentos de IA.'),
    ('Inteligencia-Artificial', 4, 'quiz', N'Quiz IA Avançado', N'5 questões sobre IA avançada e ética.'),
    ('Inteligencia-Artificial', 5, 'avaliacao', N'Avaliação Final', N'10 questões sobre Inteligência Artificial.')
) AS v (chave, ordem, tipo, titulo, descricao)
JOIN curso cu ON cu.chave = v.chave;
GO
