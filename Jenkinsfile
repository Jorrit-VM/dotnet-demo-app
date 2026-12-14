// Declaratieve pipeline voor de todo-app (labo 2.7)
// Build -> unit tests tegen een wegwerp-database -> deploy naar staging -> smoke test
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
        TAG     = "${env.BUILD_NUMBER}"
        NETWORK = 'todoapp-staging-net'
        DB      = 'todoapp-staging-db'
        APP     = 'todoapp-staging'
        TEST_DB = "todoapp-testdb-${env.BUILD_NUMBER}"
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
    }

    post {
        always {
            sh 'docker image prune -f'   // oude, ongebruikte image-lagen opruimen
        }
        success { echo "Staging OK: http://172.16.0.10:8081" }
        failure { echo "Pipeline mislukt -- bekijk de eerste fout in de Console Output" }
    }
}