CREATE TABLE ALERTA 
    ( 
     id_alerta          NUMBER (8)  NOT NULL , 
     id_estabelecimento NUMBER (6)  NOT NULL , 
     id_equipamento     NUMBER (6) , 
     tipo_alerta        VARCHAR2 (20)  NOT NULL , 
     mensagem           VARCHAR2 (250)  NOT NULL , 
     dt_alerta          DATE DEFAULT SYSDATE  NOT NULL , 
     status_alerta      VARCHAR2 (10) DEFAULT 'ABERTO'  NOT NULL 
    ) 
;

ALTER TABLE ALERTA 
    ADD CONSTRAINT CK_TIPO_ALERTA 
    CHECK (tipo_alerta IN ('EXCESSO_META','OCIOSO')) 
;

ALTER TABLE ALERTA 
    ADD CONSTRAINT CK_STATUS_ALERTA 
    CHECK (status_alerta IN ('ABERTO','RESOLVIDO')) 
;

ALTER TABLE ALERTA 
    ADD CONSTRAINT ALERTA_PK PRIMARY KEY ( id_alerta ) ;

CREATE TABLE EQUIPAMENTO 
    ( 
     id_equipamento     NUMBER (6)  NOT NULL , 
     nome               VARCHAR2 (60)  NOT NULL , 
     tipo               VARCHAR2 (30)  NOT NULL , 
     potencia_w         NUMBER (7)  NOT NULL , 
     status             VARCHAR2 (10) DEFAULT 'DESLIGADO'  NOT NULL , 
     id_estabelecimento NUMBER (6)  NOT NULL 
    ) 
;

ALTER TABLE EQUIPAMENTO 
    ADD CONSTRAINT CK_EQUIP_POTENCIA 
    CHECK (potencia_w > 0) 
;

ALTER TABLE EQUIPAMENTO 
    ADD CONSTRAINT CK_EQUIP_STATUS 
    CHECK (status IN ('LIGADO','DESLIGADO','OCIOSO')) 
;

ALTER TABLE EQUIPAMENTO 
    ADD CONSTRAINT EQUIPAMENTO_PK PRIMARY KEY ( id_equipamento ) ;

CREATE TABLE ESTABELECIMENTO 
    ( 
     id_estabelecimento NUMBER (6)  NOT NULL , 
     nome               VARCHAR2 (80)  NOT NULL , 
     tipo_negocio       VARCHAR2 (40)  NOT NULL , 
     cidade             VARCHAR2 (60)  NOT NULL , 
     uf                 CHAR (2)  NOT NULL 
    ) 
;

ALTER TABLE ESTABELECIMENTO 
    ADD CONSTRAINT ESTABELECIMENTO_PK PRIMARY KEY ( id_estabelecimento ) ;

CREATE TABLE LEITURA_CONSUMO 
    ( 
     id_leitura     NUMBER (8)  NOT NULL , 
     id_equipamento NUMBER (6)  NOT NULL , 
     dt_leitura     DATE DEFAULT SYSDATE  NOT NULL , 
     consumo_kwh    NUMBER (10,3)  NOT NULL , 
     horas_medidas  NUMBER (5,2)  NOT NULL 
    ) 
;

ALTER TABLE LEITURA_CONSUMO 
    ADD CONSTRAINT CK_LEIT_HORAS 
    CHECK (horas_medidas > 0) 
;

ALTER TABLE LEITURA_CONSUMO 
    ADD CONSTRAINT LEITURA_CONSUMO_PK PRIMARY KEY ( id_leitura ) ;

CREATE TABLE META_CONSUMO 
    ( 
     id_meta               NUMBER (6)  NOT NULL , 
     mes                   NUMBER (2)  NOT NULL , 
     ano                   NUMBER (4)  NOT NULL , 
     limite_kwh            NUMBER (10,2)  NOT NULL , 
     consumo_realizado_kwh NUMBER (10,3) DEFAULT 0  NOT NULL , 
     id_estabelecimento    NUMBER (6)  NOT NULL 
    ) 
;

ALTER TABLE META_CONSUMO 
    ADD CONSTRAINT CK_MES 
    CHECK (mes BETWEEN 1 AND 12) 
;

ALTER TABLE META_CONSUMO 
    ADD CONSTRAINT CK_ANO 
    CHECK (ano >= 2020) 
;

ALTER TABLE META_CONSUMO 
    ADD CONSTRAINT CK_LIMITE_KWH 
    CHECK (limite_kwh > 0) 
;

ALTER TABLE META_CONSUMO 
    ADD CONSTRAINT META_CONSUMO_PK PRIMARY KEY ( id_meta ) ;

ALTER TABLE META_CONSUMO 
    ADD CONSTRAINT UK_META_ESTAB_MES_ANO UNIQUE ( id_estabelecimento , mes , ano ) ;

ALTER TABLE ALERTA 
    ADD CONSTRAINT ALERTA_EQUIPAMENTO_FK FOREIGN KEY 
    ( 
     id_equipamento
    ) 
    REFERENCES EQUIPAMENTO 
    ( 
     id_equipamento
    ) 
;

ALTER TABLE ALERTA 
    ADD CONSTRAINT ALERTA_ESTABELECIMENTO_FK FOREIGN KEY 
    ( 
     id_estabelecimento
    ) 
    REFERENCES ESTABELECIMENTO 
    ( 
     id_estabelecimento
    ) 
;

ALTER TABLE EQUIPAMENTO 
    ADD CONSTRAINT EQUIPAMENTO_ESTABELECIMENTO_FK FOREIGN KEY 
    ( 
     id_estabelecimento
    ) 
    REFERENCES ESTABELECIMENTO 
    ( 
     id_estabelecimento
    ) 
;

ALTER TABLE LEITURA_CONSUMO 
    ADD CONSTRAINT LEITURA_CONSUMO_EQUIPAMENTO_FK FOREIGN KEY 
    ( 
     id_equipamento
    ) 
    REFERENCES EQUIPAMENTO 
    ( 
     id_equipamento
    ) 
;

ALTER TABLE META_CONSUMO 
    ADD CONSTRAINT META_ESTAB_FK FOREIGN KEY 
    ( 
     id_estabelecimento
    ) 
    REFERENCES ESTABELECIMENTO 
    ( 
     id_estabelecimento
    ) 
;

CREATE SEQUENCE SEQ_ALERTA START WITH 100 INCREMENT BY 1;

CREATE OR REPLACE TRIGGER TRG_VALIDA_LEITURA
BEFORE INSERT ON LEITURA_CONSUMO
FOR EACH ROW
DECLARE
    v_potencia_w  EQUIPAMENTO.potencia_w%TYPE;
    v_consumo_max NUMBER;
BEGIN
    SELECT potencia_w
      INTO v_potencia_w
      FROM EQUIPAMENTO
     WHERE id_equipamento = :NEW.id_equipamento;

    v_consumo_max := v_potencia_w / 1000 * :NEW.horas_medidas;

    IF :NEW.consumo_kwh < 0 THEN
        RAISE_APPLICATION_ERROR(-20001, 'Leitura inválida: consumo negativo.');
    ELSIF :NEW.consumo_kwh > v_consumo_max THEN
        RAISE_APPLICATION_ERROR(-20002, 'Leitura inválida: consumo de '
            || :NEW.consumo_kwh || ' kWh excede o máximo possível de '
            || v_consumo_max || ' kWh para este equipamento.');
    END IF;
EXCEPTION
    WHEN NO_DATA_FOUND THEN
        RAISE_APPLICATION_ERROR(-20003, 'Equipamento não encontrado.');
END;
/

CREATE OR REPLACE TRIGGER TRG_ACUMULA_CONSUMO
AFTER INSERT ON LEITURA_CONSUMO
FOR EACH ROW
DECLARE
    v_id_estabelecimento EQUIPAMENTO.id_estabelecimento%TYPE;
BEGIN
    SELECT id_estabelecimento
      INTO v_id_estabelecimento
      FROM EQUIPAMENTO
     WHERE id_equipamento = :NEW.id_equipamento;

    UPDATE META_CONSUMO
       SET consumo_realizado_kwh = consumo_realizado_kwh + :NEW.consumo_kwh
     WHERE id_estabelecimento = v_id_estabelecimento
       AND mes = EXTRACT(MONTH FROM :NEW.dt_leitura)
       AND ano = EXTRACT(YEAR FROM :NEW.dt_leitura);
END;
/

CREATE OR REPLACE TRIGGER TRG_ALERTA_EXCESSO
AFTER UPDATE OF consumo_realizado_kwh ON META_CONSUMO
FOR EACH ROW
WHEN (OLD.consumo_realizado_kwh <= NEW.limite_kwh
      AND NEW.consumo_realizado_kwh > NEW.limite_kwh)
BEGIN
    INSERT INTO ALERTA (id_alerta, id_estabelecimento, id_equipamento,
                        tipo_alerta, mensagem, dt_alerta, status_alerta)
    VALUES (SEQ_ALERTA.NEXTVAL, :NEW.id_estabelecimento, NULL,
            'EXCESSO_META',
            'Meta de ' || :NEW.mes || '/' || :NEW.ano || ' ultrapassada: '
            || :NEW.consumo_realizado_kwh || ' kWh consumidos de um limite de '
            || :NEW.limite_kwh || ' kWh.',
            SYSDATE, 'ABERTO');
END;
/

CREATE OR REPLACE TRIGGER TRG_EQUIP_OCIOSO
AFTER INSERT ON LEITURA_CONSUMO
FOR EACH ROW
WHEN (NEW.consumo_kwh > 0)
DECLARE
    v_status             EQUIPAMENTO.status%TYPE;
    v_nome               EQUIPAMENTO.nome%TYPE;
    v_id_estabelecimento EQUIPAMENTO.id_estabelecimento%TYPE;
BEGIN
    SELECT status, nome, id_estabelecimento
      INTO v_status, v_nome, v_id_estabelecimento
      FROM EQUIPAMENTO
     WHERE id_equipamento = :NEW.id_equipamento;

    IF v_status = 'DESLIGADO' THEN
        UPDATE EQUIPAMENTO
           SET status = 'OCIOSO'
         WHERE id_equipamento = :NEW.id_equipamento;

        INSERT INTO ALERTA (id_alerta, id_estabelecimento, id_equipamento,
                            tipo_alerta, mensagem, dt_alerta, status_alerta)
        VALUES (SEQ_ALERTA.NEXTVAL, v_id_estabelecimento, :NEW.id_equipamento,
                'OCIOSO',
                'Equipamento "' || v_nome || '" consumiu ' || :NEW.consumo_kwh
                || ' kWh estando desligado. Verifique se foi esquecido ligado.',
                SYSDATE, 'ABERTO');
    END IF;
END;
/


-- ESTABELECIMENTO (5 registros)
INSERT INTO ESTABELECIMENTO (id_estabelecimento, nome, tipo_negocio, cidade, uf)
VALUES (1, 'Padaria Pão Dourado', 'Padaria', 'Belo Horizonte', 'MG');

INSERT INTO ESTABELECIMENTO (id_estabelecimento, nome, tipo_negocio, cidade, uf)
VALUES (2, 'Mercado Bom Preço', 'Mercado', 'São Paulo', 'SP');

INSERT INTO ESTABELECIMENTO (id_estabelecimento, nome, tipo_negocio, cidade, uf)
VALUES (3, 'Academia Corpo Ativo', 'Academia', 'Curitiba', 'PR');

INSERT INTO ESTABELECIMENTO (id_estabelecimento, nome, tipo_negocio, cidade, uf)
VALUES (4, 'Farmácia Vida Saudável', 'Farmácia', 'Recife', 'PE');

INSERT INTO ESTABELECIMENTO (id_estabelecimento, nome, tipo_negocio, cidade, uf)
VALUES (5, 'Restaurante Sabor Caseiro', 'Restaurante', 'Porto Alegre', 'RS');

-- EQUIPAMENTO (10 registros)
-- Os equipamentos 5 e 10 estão DESLIGADOS para testar o trigger de ociosidade
INSERT INTO EQUIPAMENTO (id_equipamento, nome, tipo, potencia_w, status, id_estabelecimento)
VALUES (1, 'Forno elétrico', 'Cocção', 3000, 'LIGADO', 1);

INSERT INTO EQUIPAMENTO (id_equipamento, nome, tipo, potencia_w, status, id_estabelecimento)
VALUES (2, 'Freezer vertical', 'Refrigeração', 500, 'LIGADO', 1);

INSERT INTO EQUIPAMENTO (id_equipamento, nome, tipo, potencia_w, status, id_estabelecimento)
VALUES (3, 'Câmara fria', 'Refrigeração', 2000, 'LIGADO', 2);

INSERT INTO EQUIPAMENTO (id_equipamento, nome, tipo, potencia_w, status, id_estabelecimento)
VALUES (4, 'Iluminação LED do salão', 'Iluminação', 400, 'LIGADO', 2);

INSERT INTO EQUIPAMENTO (id_equipamento, nome, tipo, potencia_w, status, id_estabelecimento)
VALUES (5, 'Ar-condicionado da musculação', 'Climatização', 1500, 'DESLIGADO', 3);

INSERT INTO EQUIPAMENTO (id_equipamento, nome, tipo, potencia_w, status, id_estabelecimento)
VALUES (6, 'Esteira ergométrica', 'Fitness', 2200, 'LIGADO', 3);

INSERT INTO EQUIPAMENTO (id_equipamento, nome, tipo, potencia_w, status, id_estabelecimento)
VALUES (7, 'Geladeira de medicamentos', 'Refrigeração', 300, 'LIGADO', 4);

INSERT INTO EQUIPAMENTO (id_equipamento, nome, tipo, potencia_w, status, id_estabelecimento)
VALUES (8, 'Ar-condicionado da loja', 'Climatização', 1200, 'LIGADO', 4);

INSERT INTO EQUIPAMENTO (id_equipamento, nome, tipo, potencia_w, status, id_estabelecimento)
VALUES (9, 'Fritadeira elétrica', 'Cocção', 2500, 'LIGADO', 5);

INSERT INTO EQUIPAMENTO (id_equipamento, nome, tipo, potencia_w, status, id_estabelecimento)
VALUES (10, 'Coifa exaustora', 'Ventilação', 350, 'DESLIGADO', 5);

-- META_CONSUMO (5 registros) - outubro/2026, consumo realizado começa em 0
-- A meta da Academia (id 3) tem limite baixo para testar o trigger de excesso
INSERT INTO META_CONSUMO (id_meta, mes, ano, limite_kwh, consumo_realizado_kwh, id_estabelecimento)
VALUES (1, 10, 2026, 900, 0, 1);

INSERT INTO META_CONSUMO (id_meta, mes, ano, limite_kwh, consumo_realizado_kwh, id_estabelecimento)
VALUES (2, 10, 2026, 1500, 0, 2);

INSERT INTO META_CONSUMO (id_meta, mes, ano, limite_kwh, consumo_realizado_kwh, id_estabelecimento)
VALUES (3, 10, 2026, 20, 0, 3);

INSERT INTO META_CONSUMO (id_meta, mes, ano, limite_kwh, consumo_realizado_kwh, id_estabelecimento)
VALUES (4, 10, 2026, 600, 0, 4);

INSERT INTO META_CONSUMO (id_meta, mes, ano, limite_kwh, consumo_realizado_kwh, id_estabelecimento)
VALUES (5, 10, 2026, 800, 0, 5);

COMMIT;

-- LEITURA_CONSUMO (10 registros) - outubro/2026
-- Todas respeitam a regra do TRG_VALIDA_LEITURA: consumo <= potencia_w / 1000 * horas_medidas
-- Cada leitura soma automaticamente na meta do mês (TRG_ACUMULA_CONSUMO)

-- Padaria: forno elétrico (3000 W) - máximo 24 kWh em 8 h
INSERT INTO LEITURA_CONSUMO (id_leitura, id_equipamento, dt_leitura, consumo_kwh, horas_medidas)
VALUES (1, 1, TO_DATE('01/10/2026 08:00', 'DD/MM/YYYY HH24:MI'), 18, 8);

-- Padaria: freezer vertical (500 W) - máximo 12 kWh em 24 h
INSERT INTO LEITURA_CONSUMO (id_leitura, id_equipamento, dt_leitura, consumo_kwh, horas_medidas)
VALUES (2, 2, TO_DATE('01/10/2026 23:59', 'DD/MM/YYYY HH24:MI'), 11.5, 24);

-- Mercado: câmara fria (2000 W) - máximo 48 kWh em 24 h
INSERT INTO LEITURA_CONSUMO (id_leitura, id_equipamento, dt_leitura, consumo_kwh, horas_medidas)
VALUES (3, 3, TO_DATE('02/10/2026 23:59', 'DD/MM/YYYY HH24:MI'), 45, 24);

-- Mercado: iluminação LED (400 W) - máximo 5,6 kWh em 14 h
INSERT INTO LEITURA_CONSUMO (id_leitura, id_equipamento, dt_leitura, consumo_kwh, horas_medidas)
VALUES (4, 4, TO_DATE('02/10/2026 22:00', 'DD/MM/YYYY HH24:MI'), 4.8, 14);

-- Academia: esteira (2200 W) - máximo 17,6 kWh em 8 h
-- Meta da Academia passa a 15 kWh (limite 20), sem alerta
INSERT INTO LEITURA_CONSUMO (id_leitura, id_equipamento, dt_leitura, consumo_kwh, horas_medidas)
VALUES (5, 6, TO_DATE('02/10/2026 21:00', 'DD/MM/YYYY HH24:MI'), 15, 8);

-- Academia: esteira (2200 W) - máximo 8,8 kWh em 4 h
-- Meta da Academia vai a 23 kWh e CRUZA o limite -> TRG_ALERTA_EXCESSO gera alerta EXCESSO_META
INSERT INTO LEITURA_CONSUMO (id_leitura, id_equipamento, dt_leitura, consumo_kwh, horas_medidas)
VALUES (6, 6, TO_DATE('03/10/2026 12:00', 'DD/MM/YYYY HH24:MI'), 8, 4);

-- Academia: ar-condicionado DESLIGADO (1500 W) - máximo 3 kWh em 2 h
-- Equipamento desligado consumindo -> TRG_EQUIP_OCIOSO muda para OCIOSO e gera alerta OCIOSO
INSERT INTO LEITURA_CONSUMO (id_leitura, id_equipamento, dt_leitura, consumo_kwh, horas_medidas)
VALUES (7, 5, TO_DATE('03/10/2026 23:00', 'DD/MM/YYYY HH24:MI'), 2.5, 2);

-- Farmácia: geladeira de medicamentos (300 W) - máximo 7,2 kWh em 24 h
INSERT INTO LEITURA_CONSUMO (id_leitura, id_equipamento, dt_leitura, consumo_kwh, horas_medidas)
VALUES (8, 7, TO_DATE('03/10/2026 23:59', 'DD/MM/YYYY HH24:MI'), 7, 24);

-- Farmácia: ar-condicionado da loja (1200 W) - máximo 12 kWh em 10 h
INSERT INTO LEITURA_CONSUMO (id_leitura, id_equipamento, dt_leitura, consumo_kwh, horas_medidas)
VALUES (9, 8, TO_DATE('04/10/2026 18:00', 'DD/MM/YYYY HH24:MI'), 9.6, 10);

-- Restaurante: fritadeira elétrica (2500 W) - máximo 15 kWh em 6 h
INSERT INTO LEITURA_CONSUMO (id_leitura, id_equipamento, dt_leitura, consumo_kwh, horas_medidas)
VALUES (10, 9, TO_DATE('04/10/2026 22:00', 'DD/MM/YYYY HH24:MI'), 12, 6);

-- ALERTA (5 registros manuais) - histórico de setembro/2026, já resolvidos
-- Os ids 1 a 5 não conflitam com os alertas automáticos, que começam em 100 (SEQ_ALERTA)
INSERT INTO ALERTA (id_alerta, id_estabelecimento, id_equipamento, tipo_alerta, mensagem, dt_alerta, status_alerta)
VALUES (1, 1, NULL, 'EXCESSO_META', 'Meta de 9/2026 ultrapassada: 950 kWh consumidos de um limite de 900 kWh.',
        TO_DATE('27/09/2026 18:00', 'DD/MM/YYYY HH24:MI'), 'RESOLVIDO');

INSERT INTO ALERTA (id_alerta, id_estabelecimento, id_equipamento, tipo_alerta, mensagem, dt_alerta, status_alerta)
VALUES (2, 2, 4, 'OCIOSO', 'Equipamento "Iluminação LED do salão" consumiu 2,4 kWh estando desligado. Verifique se foi esquecido ligado.',
        TO_DATE('12/09/2026 07:30', 'DD/MM/YYYY HH24:MI'), 'RESOLVIDO');

INSERT INTO ALERTA (id_alerta, id_estabelecimento, id_equipamento, tipo_alerta, mensagem, dt_alerta, status_alerta)
VALUES (3, 3, 6, 'OCIOSO', 'Equipamento "Esteira ergométrica" consumiu 1,1 kWh estando desligado. Verifique se foi esquecido ligado.',
        TO_DATE('15/09/2026 06:00', 'DD/MM/YYYY HH24:MI'), 'RESOLVIDO');

INSERT INTO ALERTA (id_alerta, id_estabelecimento, id_equipamento, tipo_alerta, mensagem, dt_alerta, status_alerta)
VALUES (4, 4, 8, 'OCIOSO', 'Equipamento "Ar-condicionado da loja" consumiu 3,6 kWh estando desligado. Verifique se foi esquecido ligado.',
        TO_DATE('20/09/2026 08:15', 'DD/MM/YYYY HH24:MI'), 'RESOLVIDO');

INSERT INTO ALERTA (id_alerta, id_estabelecimento, id_equipamento, tipo_alerta, mensagem, dt_alerta, status_alerta)
VALUES (5, 5, NULL, 'EXCESSO_META', 'Meta de 9/2026 ultrapassada: 830 kWh consumidos de um limite de 800 kWh.',
        TO_DATE('29/09/2026 21:00', 'DD/MM/YYYY HH24:MI'), 'RESOLVIDO');

COMMIT;


SELECT id_meta, limite_kwh, consumo_realizado_kwh FROM META_CONSUMO ORDER BY id_meta;
SELECT id_alerta, tipo_alerta, id_equipamento, status_alerta FROM ALERTA ORDER BY id_alerta;
SELECT id_equipamento, status FROM EQUIPAMENTO WHERE id_equipamento = 5;

