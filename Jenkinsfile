// Declaratieve pipeline voor de todo-app (labo 2.7)
// Build -> unit tests tegen een wegwerp-database -> staging (infra010) -> smoke test
//       -> productie (app op dmz010, database op dmz020) -> smoke test
pipeline {
    agent any

    options {
        disableConcurrentBuilds()
        timeout(time: 20, unit: 'MINUTES')
    }

    triggers {
        pollSCM('H/5 * * * *')
    }

    environment {
        TAG          = "${env.BUILD_NUMBER}"
        NETWORK      = 'todoapp-staging-net'
        DB           = 'todoapp-staging-db'
        APP          = 'todoapp-staging'
        TEST_DB      = "todoapp-testdb-${env.BUILD_NUMBER}"
        PROD_HOST    = '192.0.2.10'                  // dmz010 (productie)
        DOCKER_PROD  = 'ssh://deploy@192.0.2.10'     // Docker van dmz010, via SSH
        PROD_DB_HOST = '192.0.2.20'                  // dmz020 (MariaDB productie)
    }

    stages {
        stage('Build') {
            steps {
                sh '''
                    docker build -t "todoapp:$TAG" ./TodoApp
                    docker build -f Dockerfile.tests -t todoapp-tests .
                    docker build -f Dockerfile.db -t todoapp-db .
                '''
            }
        }

        stage('Unit tests') {
            steps {
                sh '''
                    # Wegwerp-database alleen voor deze build.
                    # Gebruiker/wachtwoord = testwaarden uit TodoApp.Tests/appsettings.Test.json
                    docker run -d --name "$TEST_DB" \
                      -e MARIADB_RANDOM_ROOT_PASSWORD=yes \
                      -e MARIADB_DATABASE=todo_test_db \
                      -e MARIADB_USER=todo_usr \
                      -e MARIADB_PASSWORD=letmeinplz \
                      todoapp-db
                    sh ci/wait-healthy.sh "$TEST_DB"

                    # De tests verbinden met localhost:3306 = de test-database
                    docker run --rm --network "container:$TEST_DB" todoapp-tests
                '''
            }
            post {
                always {
                    sh 'docker rm -f "$TEST_DB" || true'
                }
            }
        }

        stage('Deploy to staging') {
            steps {
                withCredentials([usernamePassword(credentialsId: 'todo-staging-db',
                                                  usernameVariable: 'DB_USER',
                                                  passwordVariable: 'DB_PASSWORD')]) {
                    sh '''
                        # Eigen netwerk: app en database vinden elkaar op containernaam
                        docker network inspect "$NETWORK" >/dev/null 2>&1 \
                          || docker network create "$NETWORK"

                        # Database: alleen aanmaken als ze nog niet bestaat (data blijft bewaard)
                        if ! docker container inspect "$DB" >/dev/null 2>&1; then
                          export MARIADB_USER="$DB_USER" MARIADB_PASSWORD="$DB_PASSWORD"
                          docker run -d --name "$DB" --restart unless-stopped \
                            --network "$NETWORK" \
                            -v todoapp-staging-db-data:/var/lib/mysql \
                            -e MARIADB_RANDOM_ROOT_PASSWORD=yes \
                            -e MARIADB_DATABASE=todo_db \
                            -e MARIADB_USER \
                            -e MARIADB_PASSWORD \
                            todoapp-db
                        fi
                        sh ci/wait-healthy.sh "$DB"

                        # App: altijd vervangen door de nieuwe versie
                        export ConnectionStrings__TodoDb="Server=$DB;Port=3306;Database=todo_db;User=$DB_USER;Password=$DB_PASSWORD;"
                        docker rm -f "$APP" || true
                        docker run -d --name "$APP" --restart unless-stopped \
                          --network "$NETWORK" \
                          -p 8081:8080 \
                          -e ConnectionStrings__TodoDb \
                          -e ASPNETCORE_ENVIRONMENT=Staging \
                          "todoapp:$TAG"
                    '''
                }
            }
        }

        stage('Smoke test staging') {
            steps {
                sh '''
                    docker run --rm --network "container:$APP" \
                      curlimages/curl:latest \
                      --fail --silent --show-error \
                      --retry 15 --retry-connrefused --retry-delay 2 \
                      http://localhost:8080/ \
                    | grep "Todo List"
                '''
            }
        }

        stage('Deploy to production') {
            steps {
                sshagent(credentials: ['dmz010-deploy']) {
                    withCredentials([usernamePassword(credentialsId: 'todo-prod-db',
                                                      usernameVariable: 'DB_USER',
                                                      passwordVariable: 'DB_PASSWORD')]) {
                        sh '''
                            # Host key van dmz010 één keer vertrouwen
                            mkdir -p ~/.ssh
                            ssh-keygen -F "$PROD_HOST" >/dev/null \
                              || ssh-keyscan -t ed25519 "$PROD_HOST" >> ~/.ssh/known_hosts

                            # 1. Exact het geteste image naar dmz010 overbrengen
                            docker save "todoapp:$TAG" | docker -H "$DOCKER_PROD" load

                            # 2. Databaseschema op dmz020 aanmaken (idempotent dankzij
                            #    CREATE TABLE IF NOT EXISTS). De MariaDB-client draait op
                            #    dmz010 (alleen dmz010 mag de database bereiken) en krijgt
                            #    schema.sql via stdin (-i).
                            export MYSQL_PWD="$DB_PASSWORD"
                            docker -H "$DOCKER_PROD" run --rm -i -e MYSQL_PWD mariadb:11 \
                              mariadb -h "$PROD_DB_HOST" -u "$DB_USER" app1_db \
                              < TodoApp/schema.sql

                            # 3. App vervangen: luistert ENKEL op 127.0.0.1 (nginx doet https)
                            export ConnectionStrings__TodoDb="Server=$PROD_DB_HOST;Port=3306;Database=app1_db;User=$DB_USER;Password=$DB_PASSWORD;"
                            docker -H "$DOCKER_PROD" rm -f todoapp || true
                            docker -H "$DOCKER_PROD" run -d --name todoapp \
                              --restart unless-stopped \
                              -p 127.0.0.1:8081:8080 \
                              -e ConnectionStrings__TodoDb \
                              -e ASPNETCORE_ENVIRONMENT=Production \
                              "todoapp:$TAG"

                            # Oude, ongebruikte images op productie opruimen
                            docker -H "$DOCKER_PROD" image prune -f
                        '''
                    }
                }
            }
        }

        stage('Smoke test production') {
            steps {
                sh '''
                    docker run --rm curlimages/curl:latest \
                      --fail --silent --show-error --insecure \
                      --retry 15 --retry-connrefused --retry-delay 2 \
                      https://todo.infra.lan/ \
                    | grep "Todo List"
                '''
            }
        }
    }

    post {
        always {
            sh 'docker image prune -f'   // oude, ongebruikte image-lagen opruimen
        }
        success { echo "Staging: http://172.16.0.10:8081 -- Productie: https://todo.infra.lan" }
        failure { echo "Pipeline mislukt -- bekijk de eerste fout in de Console Output" }
    }
}